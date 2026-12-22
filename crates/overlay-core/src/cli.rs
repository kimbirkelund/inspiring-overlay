#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Command {
    Start,
    Show,
    Quit,
    Unknown(Vec<String>),
}

/// `args` excludes the program name.
pub fn parse<I>(args: I) -> Command
where
    I: IntoIterator,
    I::Item: Into<String>,
{
    let args: Vec<String> = args.into_iter().map(Into::into).collect();
    match args.iter().map(String::as_str).collect::<Vec<_>>()[..] {
        [] => Command::Start,
        ["show"] => Command::Show,
        ["quit"] => Command::Quit,
        _ => Command::Unknown(args),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn no_argument_is_a_plain_start() {
        assert_eq!(parse(Vec::<String>::new()), Command::Start);
    }

    // ROV-2
    #[test]
    fn show_and_quit_are_recognised() {
        assert_eq!(parse(["show"]), Command::Show);
        assert_eq!(parse(["quit"]), Command::Quit);
    }

    #[test]
    fn anything_else_is_unknown_and_keeps_the_arguments() {
        for args in [&["hide"][..], &["Show"], &[""], &["show", "now"]] {
            assert_eq!(
                parse(args.iter().copied()),
                Command::Unknown(args.iter().map(|a| a.to_string()).collect())
            );
        }
    }
}
