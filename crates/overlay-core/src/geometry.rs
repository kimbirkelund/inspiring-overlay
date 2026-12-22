//! Top-left origin, y grows downwards. Any unit, as long as all inputs share it.

use serde::Serialize;

#[derive(Debug, Clone, Copy, PartialEq, Serialize)]
pub struct Point {
    pub x: f64,
    pub y: f64,
}

impl Point {
    /// Converts from a bottom-left origin, as macOS reports the pointer.
    pub fn from_bottom_left(x: f64, y: f64, primary_screen_height: f64) -> Self {
        Self {
            x,
            y: primary_screen_height - y,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize)]
pub struct Size {
    pub width: f64,
    pub height: f64,
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize)]
pub struct Rect {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

impl Rect {
    pub fn contains(&self, point: Point) -> bool {
        (self.x..self.x + self.width).contains(&point.x)
            && (self.y..self.y + self.height).contains(&point.y)
    }
}

pub fn max_size(work_area: Rect, screen_height: f64) -> Size {
    Size {
        width: work_area.width.min(screen_height * 16.0 / 9.0) / 2.0,
        height: work_area.height / 2.0,
    }
}

/// The window frame for content of the given natural size: scaled down uniformly
/// if it exceeds the maximum, in the bottom-left corner of the work area.
pub fn overlay_frame(work_area: Rect, screen_height: f64, content: Size) -> Rect {
    let max = max_size(work_area, screen_height);
    let scale = 1.0_f64
        .min(max.width / content.width)
        .min(max.height / content.height);
    let height = content.height * scale;
    Rect {
        x: work_area.x,
        y: work_area.y + work_area.height - height,
        width: content.width * scale,
        height,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn rect(x: f64, y: f64, width: f64, height: f64) -> Rect {
        Rect {
            x,
            y,
            width,
            height,
        }
    }

    fn size(width: f64, height: f64) -> Size {
        Size { width, height }
    }

    // ROV-12
    #[test]
    fn maximum_is_half_the_work_area() {
        let work = rect(0.0, 25.0, 1600.0, 900.0);

        assert_eq!(max_size(work, 1000.0), size(800.0, 450.0));
    }

    // ROV-12
    #[test]
    fn maximum_width_on_a_wide_screen_follows_the_full_screen_height() {
        let work = rect(0.0, 0.0, 5120.0, 1400.0);

        assert_eq!(max_size(work, 1440.0), size(1280.0, 700.0));
    }

    // ROV-11, ROV-12
    #[test]
    fn content_within_the_maximum_keeps_its_size_in_the_bottom_left() {
        let work = rect(80.0, 25.0, 1600.0, 900.0);

        assert_eq!(
            overlay_frame(work, 1000.0, size(300.0, 200.0)),
            rect(80.0, 725.0, 300.0, 200.0)
        );
    }

    // ROV-12
    #[test]
    fn oversized_content_shrinks_uniformly_to_fit() {
        let work = rect(0.0, 0.0, 1600.0, 900.0);

        assert_eq!(
            overlay_frame(work, 1000.0, size(1600.0, 450.0)),
            rect(0.0, 675.0, 800.0, 225.0)
        );
        assert_eq!(
            overlay_frame(work, 1000.0, size(400.0, 1800.0)),
            rect(0.0, 450.0, 100.0, 450.0)
        );
    }

    #[test]
    fn empty_content_gives_an_empty_frame() {
        let work = rect(0.0, 0.0, 1600.0, 900.0);

        assert_eq!(
            overlay_frame(work, 1000.0, size(0.0, 0.0)),
            rect(0.0, 900.0, 0.0, 0.0)
        );
    }

    // ROV-8
    #[test]
    fn contains_includes_the_near_edges_and_excludes_the_far_ones() {
        let frame = rect(10.0, 20.0, 100.0, 50.0);
        let hit = |x, y| frame.contains(Point { x, y });

        assert!(hit(10.0, 20.0));
        assert!(hit(109.9, 69.9));
        assert!(!hit(9.9, 30.0));
        assert!(!hit(110.0, 30.0));
        assert!(!hit(50.0, 19.9));
        assert!(!hit(50.0, 70.0));
    }

    #[test]
    fn bottom_left_points_are_flipped_against_the_primary_screen() {
        assert_eq!(
            Point::from_bottom_left(5.0, 100.0, 1000.0),
            Point { x: 5.0, y: 900.0 }
        );
    }
}
