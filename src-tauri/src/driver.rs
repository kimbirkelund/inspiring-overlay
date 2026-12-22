//! Runs the overlay: takes inputs from any thread, one at a time, and carries out their effects.

use std::sync::mpsc::{self, Receiver, RecvTimeoutError, Sender};
use std::thread;
use std::time::{Duration, Instant};

use overlay_core::events::Event;
use overlay_core::geometry::{Point, Rect, Size};
use overlay_core::state::{Effect, HideReason, Input, Overlay, Trigger};
use tauri::{Emitter, WebviewWindow};

use crate::logging::Log;
use crate::platform::{self, Shown};

const FADE_IN: &str = "overlay:fade-in";
const FADE_OUT: &str = "overlay:fade-out";

/// Longer than the page takes to report the end of its fade-out.
const FADE_OUT_TIMEOUT: Duration = Duration::from_secs(1);

#[derive(Debug, Clone, Copy)]
pub enum Message {
    Input(Input),
    ContentSize(Size),
    /// A click anywhere on screen, in the coordinates of the platform.
    Click(Point),
}

/// Never blocks the caller. Messages sent before [`start`] wait for it.
#[derive(Clone)]
pub struct Driver {
    sender: Sender<Message>,
}

impl Driver {
    pub fn new() -> (Self, Receiver<Message>) {
        let (sender, receiver) = mpsc::channel();
        (Self { sender }, receiver)
    }

    pub fn input(&self, input: Input) {
        self.send(Message::Input(input));
    }

    pub fn content_size(&self, size: Size) {
        self.send(Message::ContentSize(size));
    }

    pub fn click(&self, point: Point) {
        self.send(Message::Click(point));
    }

    fn send(&self, message: Message) {
        // Fails only while the app is shutting down.
        let _ = self.sender.send(message);
    }
}

pub fn start(receiver: Receiver<Message>, window: WebviewWindow, log: Log) {
    thread::spawn(move || run(receiver, FADE_OUT_TIMEOUT, &Screen { window, log }));
}

trait Stage {
    /// Returns the overlay's frame.
    fn fade_in(&self, content: Size) -> platform::Result<Rect>;
    fn fade_out(&self) -> platform::Result<()>;
    fn order_out(&self) -> platform::Result<()>;
    fn log(&self, event: Event);
}

struct Screen {
    window: WebviewWindow,
    log: Log,
}

impl Stage for Screen {
    fn fade_in(&self, content: Size) -> platform::Result<Rect> {
        let Shown { window, frame } = platform::show_overlay(&self.window, content)?;
        self.window.emit(FADE_IN, ())?;
        self.log(Event::OverlayShown { window, frame });
        Ok(frame)
    }

    fn fade_out(&self) -> platform::Result<()> {
        Ok(self.window.emit(FADE_OUT, ())?)
    }

    fn order_out(&self) -> platform::Result<()> {
        platform::hide_overlay(&self.window)
    }

    fn log(&self, event: Event) {
        self.log.write(&event);
    }
}

/// Handles messages until every [`Driver`] is gone. A page that does not report the end of its
/// fade-out within `fade_out_timeout` counts as done, so the overlay cannot get stuck.
fn run(receiver: Receiver<Message>, fade_out_timeout: Duration, stage: &impl Stage) {
    let mut flow = Flow::default();
    let mut deadline: Option<Instant> = None;
    loop {
        let received = match deadline {
            Some(deadline) => {
                receiver.recv_timeout(deadline.saturating_duration_since(Instant::now()))
            }
            None => receiver.recv().map_err(RecvTimeoutError::from),
        };
        let message = match received {
            Ok(message) => message,
            Err(RecvTimeoutError::Timeout) => Message::Input(Input::FadeOutDone),
            Err(RecvTimeoutError::Disconnected) => return,
        };
        let Some(effect) = flow.handle(message) else {
            continue;
        };
        match effect {
            Effect::FadeOut => deadline = Some(Instant::now() + fade_out_timeout),
            Effect::OrderOut(_) => deadline = None,
            Effect::FadeIn | Effect::IgnoreTrigger(_) => {}
        }
        if let Err(error) = carry_out(effect, &mut flow, stage) {
            stage.log(Event::Error {
                message: format!("cannot carry out {effect:?}: {error}"),
            });
        }
    }
}

fn carry_out(effect: Effect, flow: &mut Flow, stage: &impl Stage) -> platform::Result<()> {
    match effect {
        Effect::FadeIn => {
            let shown = flow
                .content
                .ok_or_else(|| "the page has not reported its size".into())
                .and_then(|content| stage.fade_in(content));
            if let Ok(frame) = shown {
                flow.frame = Some(frame);
            } else {
                flow.handle(Message::Input(Input::ShowFailed));
                if let Err(error) = stage.order_out() {
                    stage.log(Event::Error {
                        message: format!("cannot order the window out: {error}"),
                    });
                }
            }
            shown.map(|_| ())
        }
        Effect::FadeOut => stage.fade_out(),
        Effect::OrderOut(reason) => {
            stage.order_out()?;
            stage.log(Event::OverlayHidden { reason });
            Ok(())
        }
        Effect::IgnoreTrigger(trigger) => {
            stage.log(Event::TriggerIgnored { trigger });
            Ok(())
        }
    }
}

/// The overlay state, with a show held back until the page has reported its size.
#[derive(Default)]
struct Flow {
    overlay: Overlay,
    content: Option<Size>,
    show: Option<Trigger>,
    frame: Option<Rect>,
}

impl Flow {
    fn handle(&mut self, message: Message) -> Option<Effect> {
        match message {
            Message::ContentSize(size) => {
                self.content = Some(size);
                let trigger = self.show.take()?;
                self.overlay.handle(Input::Show(trigger))
            }
            Message::Input(Input::Show(trigger)) if self.content.is_none() => {
                if self.show.is_some() {
                    Some(Effect::IgnoreTrigger(trigger))
                } else {
                    self.show = Some(trigger);
                    None
                }
            }
            Message::Input(input) => self.overlay.handle(input),
            Message::Click(point) => {
                if self.frame?.contains(point) {
                    self.overlay.handle(Input::Hide(HideReason::Click))
                } else {
                    None
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use std::cell::Cell;

    use super::*;

    const SHOW: Message = Message::Input(Input::Show(Trigger::Show));
    const UNLOCK: Message = Message::Input(Input::Show(Trigger::Unlock));
    const KEY: Message = Message::Input(Input::Hide(HideReason::Key));
    const SIZE: Message = Message::ContentSize(Size {
        width: 300.0,
        height: 200.0,
    });

    fn effects(messages: &[Message]) -> Vec<Option<Effect>> {
        let mut flow = Flow::default();
        messages
            .iter()
            .map(|&message| flow.handle(message))
            .collect()
    }

    // ROV-2
    #[test]
    fn a_show_before_the_page_is_ready_waits_for_its_size() {
        assert_eq!(effects(&[SHOW, SIZE]), [None, Some(Effect::FadeIn)]);
    }

    #[test]
    fn a_ready_page_shows_at_once() {
        assert_eq!(effects(&[SIZE, SHOW]), [None, Some(Effect::FadeIn)]);
    }

    // ROV-3
    #[test]
    fn a_trigger_during_the_wait_is_ignored() {
        assert_eq!(
            effects(&[SHOW, UNLOCK, SIZE]),
            [
                None,
                Some(Effect::IgnoreTrigger(Trigger::Unlock)),
                Some(Effect::FadeIn)
            ]
        );
    }

    #[test]
    fn a_hide_during_the_wait_does_not_cancel_the_show() {
        assert_eq!(
            effects(&[SHOW, KEY, SIZE]),
            [None, None, Some(Effect::FadeIn)]
        );
    }

    #[test]
    fn a_new_size_does_not_show_again() {
        assert_eq!(
            effects(&[SHOW, SIZE, SIZE]),
            [None, Some(Effect::FadeIn), None]
        );
    }

    const FRAME: Rect = Rect {
        x: -10.0,
        y: 100.0,
        width: 300.0,
        height: 200.0,
    };
    const INSIDE: Message = Message::Click(Point { x: -1.0, y: 150.0 });
    const OUTSIDE: Message = Message::Click(Point { x: 1.0, y: 99.0 });
    const FADED_OUT: Message = Message::Input(Input::FadeOutDone);
    const LONG: Duration = Duration::from_secs(3600);

    #[derive(Debug, PartialEq)]
    enum Call {
        FadeIn,
        FadeOut,
        OrderOut,
        Log(Event),
    }

    struct FakeStage {
        calls: Sender<Call>,
        failing_fade_ins: Cell<u32>,
    }

    impl FakeStage {
        fn new(failing_fade_ins: u32) -> (Self, Receiver<Call>) {
            let (calls, receiver) = mpsc::channel();
            let failing_fade_ins = Cell::new(failing_fade_ins);
            (
                Self {
                    calls,
                    failing_fade_ins,
                },
                receiver,
            )
        }

        fn call(&self, call: Call) -> platform::Result<()> {
            Ok(self.calls.send(call)?)
        }
    }

    impl Stage for FakeStage {
        fn fade_in(&self, _content: Size) -> platform::Result<Rect> {
            self.call(Call::FadeIn)?;
            match self.failing_fade_ins.get() {
                0 => Ok(FRAME),
                left => {
                    self.failing_fade_ins.set(left - 1);
                    Err("no window".into())
                }
            }
        }

        fn fade_out(&self) -> platform::Result<()> {
            self.call(Call::FadeOut)
        }

        fn order_out(&self) -> platform::Result<()> {
            self.call(Call::OrderOut)
        }

        fn log(&self, event: Event) {
            self.call(Call::Log(event)).unwrap();
        }
    }

    fn hidden() -> Call {
        Call::Log(Event::OverlayHidden {
            reason: HideReason::Key,
        })
    }

    fn ignored() -> Call {
        Call::Log(Event::TriggerIgnored {
            trigger: Trigger::Show,
        })
    }

    fn calls(messages: &[Message], failing_fade_ins: u32) -> Vec<Call> {
        let (driver, receiver) = Driver::new();
        for &message in messages {
            driver.send(message);
        }
        drop(driver);
        let (stage, calls) = FakeStage::new(failing_fade_ins);
        run(receiver, LONG, &stage);
        drop(stage);
        calls.iter().collect()
    }

    #[test]
    fn a_missing_fade_out_reply_is_replaced_after_the_timeout() {
        let (driver, receiver) = Driver::new();
        let (stage, calls) = FakeStage::new(0);
        let worker = thread::spawn(move || run(receiver, Duration::from_millis(1), &stage));
        let next = || calls.recv_timeout(Duration::from_secs(10)).unwrap();

        for message in [SIZE, SHOW, KEY] {
            driver.send(message);
        }
        for expected in [Call::FadeIn, Call::FadeOut, Call::OrderOut, hidden()] {
            assert_eq!(next(), expected);
        }

        // The late reply arrives during the next show, which stays up.
        for message in [SHOW, FADED_OUT, SHOW] {
            driver.send(message);
        }
        assert_eq!(next(), Call::FadeIn);
        assert_eq!(next(), ignored());

        drop(driver);
        worker.join().unwrap();
        assert_eq!(calls.iter().next(), None);
    }

    // ROV-8
    #[test]
    fn only_a_click_inside_the_frame_hides() {
        assert_eq!(calls(&[SIZE, SHOW, OUTSIDE], 0), [Call::FadeIn]);
        assert_eq!(
            calls(&[SIZE, SHOW, INSIDE, FADED_OUT], 0),
            [
                Call::FadeIn,
                Call::FadeOut,
                Call::OrderOut,
                Call::Log(Event::OverlayHidden {
                    reason: HideReason::Click
                })
            ]
        );
    }

    #[test]
    fn a_click_while_hidden_does_nothing() {
        assert_eq!(calls(&[INSIDE], 0), []);
        assert_eq!(
            calls(&[SIZE, SHOW, KEY, FADED_OUT, INSIDE], 0),
            [Call::FadeIn, Call::FadeOut, Call::OrderOut, hidden()]
        );
    }

    #[test]
    fn a_duplicate_fade_out_reply_is_harmless() {
        assert_eq!(
            calls(&[SIZE, SHOW, KEY, FADED_OUT, FADED_OUT, SHOW, SHOW], 0),
            [
                Call::FadeIn,
                Call::FadeOut,
                Call::OrderOut,
                hidden(),
                Call::FadeIn,
                ignored()
            ]
        );
    }

    #[test]
    fn a_failed_show_orders_out_and_lets_a_later_show_work() {
        assert_eq!(
            calls(&[SIZE, SHOW, SHOW], 1),
            [
                Call::FadeIn,
                Call::OrderOut,
                Call::Log(Event::Error {
                    message: "cannot carry out FadeIn: no window".into()
                }),
                Call::FadeIn
            ]
        );
    }
}
