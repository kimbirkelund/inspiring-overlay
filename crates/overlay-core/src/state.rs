use serde::Serialize;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Trigger {
    Unlock,
    Show,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum HideReason {
    Key,
    Click,
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub enum State {
    #[default]
    Hidden,
    FadingIn,
    Shown,
    FadingOut(HideReason),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Input {
    Show(Trigger),
    Hide(HideReason),
    /// Carrying out [`Effect::FadeIn`] failed, so nothing is on screen.
    ShowFailed,
    FadeInDone,
    FadeOutDone,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Effect {
    /// Order the window in and start the fade-in.
    FadeIn,
    /// Start the fade-out from the current opacity.
    FadeOut,
    /// Order the window out and report the hide.
    OrderOut(HideReason),
    IgnoreTrigger(Trigger),
}

#[derive(Debug, Default)]
pub struct Overlay {
    state: State,
}

impl Overlay {
    pub fn state(&self) -> State {
        self.state
    }

    /// Input that means nothing in the current state changes nothing.
    pub fn handle(&mut self, input: Input) -> Option<Effect> {
        let (next, effect) = match (self.state, input) {
            (State::Hidden, Input::Show(_)) => (State::FadingIn, Effect::FadeIn),
            (state, Input::Show(trigger)) => (state, Effect::IgnoreTrigger(trigger)),
            (State::FadingIn | State::Shown, Input::Hide(reason)) => {
                (State::FadingOut(reason), Effect::FadeOut)
            }
            (State::FadingIn, Input::ShowFailed) => {
                self.state = State::Hidden;
                return None;
            }
            (State::FadingIn, Input::FadeInDone) => {
                self.state = State::Shown;
                return None;
            }
            (State::FadingOut(reason), Input::FadeOutDone) => {
                (State::Hidden, Effect::OrderOut(reason))
            }
            _ => return None,
        };
        self.state = next;
        Some(effect)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const INPUTS_TO_HIDDEN: &[Input] = &[];
    const TO_FADING_IN: &[Input] = &[Input::Show(Trigger::Show)];
    const TO_SHOWN: &[Input] = &[Input::Show(Trigger::Show), Input::FadeInDone];
    const TO_FADING_OUT: &[Input] = &[Input::Show(Trigger::Show), Input::Hide(HideReason::Key)];

    fn after(inputs: &[Input]) -> Overlay {
        let mut overlay = Overlay::default();
        for &input in inputs {
            overlay.handle(input);
        }
        overlay
    }

    // ROV-1, ROV-2, ROV-10
    #[test]
    fn either_trigger_fades_in_a_hidden_overlay() {
        for trigger in [Trigger::Unlock, Trigger::Show] {
            let mut overlay = Overlay::default();

            assert_eq!(overlay.handle(Input::Show(trigger)), Some(Effect::FadeIn));
            assert_eq!(overlay.state(), State::FadingIn);
        }
    }

    #[test]
    fn finished_fade_in_leaves_the_overlay_shown() {
        let mut overlay = after(TO_FADING_IN);

        assert_eq!(overlay.handle(Input::FadeInDone), None);
        assert_eq!(overlay.state(), State::Shown);
    }

    #[test]
    fn failed_show_hides_without_effect_so_a_later_trigger_works() {
        let mut overlay = after(TO_FADING_IN);

        assert_eq!(overlay.handle(Input::ShowFailed), None);
        assert_eq!(overlay.state(), State::Hidden);
        assert_eq!(
            overlay.handle(Input::Show(Trigger::Unlock)),
            Some(Effect::FadeIn)
        );
    }

    // ROV-3
    #[test]
    fn triggers_are_ignored_unless_hidden() {
        for inputs in [TO_FADING_IN, TO_SHOWN, TO_FADING_OUT] {
            let mut overlay = after(inputs);
            let before = overlay.state();

            assert_eq!(
                overlay.handle(Input::Show(Trigger::Unlock)),
                Some(Effect::IgnoreTrigger(Trigger::Unlock))
            );
            assert_eq!(overlay.state(), before);
        }
    }

    // ROV-7, ROV-8, ROV-10
    #[test]
    fn hide_fades_out_when_shown_or_still_fading_in() {
        for inputs in [TO_FADING_IN, TO_SHOWN] {
            for reason in [HideReason::Key, HideReason::Click] {
                let mut overlay = after(inputs);

                assert_eq!(overlay.handle(Input::Hide(reason)), Some(Effect::FadeOut));
                assert_eq!(overlay.state(), State::FadingOut(reason));
            }
        }
    }

    #[test]
    fn finished_fade_out_orders_out_with_the_first_hide_reason() {
        let mut overlay = after(TO_FADING_OUT);
        overlay.handle(Input::Hide(HideReason::Click));

        assert_eq!(
            overlay.handle(Input::FadeOutDone),
            Some(Effect::OrderOut(HideReason::Key))
        );
        assert_eq!(overlay.state(), State::Hidden);
    }

    #[test]
    fn meaningless_input_changes_nothing() {
        let cases = [
            (INPUTS_TO_HIDDEN, Input::Hide(HideReason::Key)),
            (INPUTS_TO_HIDDEN, Input::FadeInDone),
            (INPUTS_TO_HIDDEN, Input::FadeOutDone),
            (INPUTS_TO_HIDDEN, Input::ShowFailed),
            (TO_SHOWN, Input::ShowFailed),
            (TO_FADING_OUT, Input::ShowFailed),
            (TO_FADING_IN, Input::FadeOutDone),
            (TO_SHOWN, Input::FadeInDone),
            (TO_SHOWN, Input::FadeOutDone),
            (TO_FADING_OUT, Input::FadeInDone),
            (TO_FADING_OUT, Input::Hide(HideReason::Click)),
        ];
        for (inputs, input) in cases {
            let mut overlay = after(inputs);
            let before = overlay.state();

            assert_eq!(overlay.handle(input), None, "{before:?} {input:?}");
            assert_eq!(overlay.state(), before, "{input:?}");
        }
    }
}
