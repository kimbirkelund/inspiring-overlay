Feature: Overlay
  The overlay appears on a show trigger, on top of everything else and without getting in the way
  of the app in use, and goes away again on a key press or a click.

  @ROV-2
  Scenario: The show command shows the overlay of the running app
    Given the app is running
    When the user runs the show command
    Then the running app shows the overlay
    And the command has ended successfully

  @ROV-2
  Scenario: The show command starts the app when it is not running
    When the user starts the app with the show command
    Then the running app shows the overlay

  @ROV-3
  Scenario: A show trigger is ignored while the overlay is shown
    Given the app is running
    And the overlay is shown
    When the user runs the show command
    Then the trigger is ignored
    And the overlay stays on screen

  @ROV-4
  Scenario: The overlay is above an app that covers the whole screen
    Given the app is running
    And another app in use covers the whole screen
    When the user runs the show command
    Then the overlay is above every other window

  @ROV-5
  Scenario: The app in use keeps the focus while the overlay comes and goes
    Given the app is running
    And another app is in use
    When the overlay is shown and hidden again
    Then the other app was in the foreground all the time
    And the other app receives key presses both while it is shown and afterwards

  @ROV-7
  Scenario Outline: Pressing <key> hides the overlay and reaches the app in use
    Given the app is running
    And another app is in use
    And the overlay is shown
    When the user presses <key>
    Then the overlay goes away because of a key press
    And the other app receives <key>

    Examples:
      | key     |
      | a       |
      | shift   |
      | control |

  @ROV-8
  Scenario: Clicking the overlay hides it and reaches the window beneath
    Given the app is running
    And another app is in use
    And the overlay is shown
    When the user clicks the overlay
    Then the overlay goes away because of a click
    And the other app receives the click

  @ROV-8
  Scenario: Moving the pointer over the overlay does not hide it
    Given the app is running
    And another app is in use
    And the overlay is shown
    When the user moves the pointer over the overlay
    Then the overlay stays on screen

  @ROV-10
  Scenario: The overlay fades in and out
    Given the app is running
    And another app is in use
    When the overlay is shown and hidden again
    Then it faded in from fully transparent to fully visible
    And it faded out from fully visible to fully transparent

  @ROV-10
  Scenario: Hiding the overlay while it fades in fades it out from where it was
    Given the app is running
    And another app is in use
    When the overlay is hidden while it is still fading in
    Then it faded out from partly visible to fully transparent

  @ROV-11 @ROV-12
  Scenario: The overlay sits in the bottom-left corner and leaves most of the screen free
    Given the app is running
    When the user runs the show command
    Then the overlay is in the bottom-left corner of the main screen's usable area
    And the overlay is no larger than the default maximum size

  @ROV-1 @operator
  Scenario: Unlocking the session shows the overlay
    Given the app is running
    And the operator has locked the session
    And the overlay has not been shown
    When the operator unlocks the session
    Then the running app shows the overlay

  @ROV-9 @operator @macos
  Scenario: Without permission to observe key presses, the overlay still works with the mouse
    Given the operator has turned off Input Monitoring and Accessibility for the terminal app
    When the app is started without those permissions
    Then the app reports which permission is missing and how to grant it
    When the user runs the show command
    Then the running app shows the overlay
    When the operator clicks the overlay
    Then the overlay goes away because of a click
