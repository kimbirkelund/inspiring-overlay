pub mod cli;
pub mod events;
pub mod geometry;
pub mod paths;
pub mod state;

pub fn window_title() -> &'static str {
    "Inspiring Overlay"
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn window_title_is_the_product_name() {
        assert_eq!(window_title(), "Inspiring Overlay");
    }
}
