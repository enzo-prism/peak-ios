# Peak 3.9 · Surf journal design

## What changed on the phone

| Task | What the 3.8 walkthrough showed | 3.9 interaction |
| --- | --- | --- |
| Start a log | The action and timer sat in matching glass capsules, and the empty library repeated the invitation to log. | Tap the wave photograph to log a finished surf. The timer has its own action. An active timer appears above the new-log action. |
| Enter a surf | On a repeat visit the date and duration controls preceded the break. The editor repeated its title in an internal heading. | The break leads for new and returning surfers. Existing defaults still apply. Time, gear, recall and rating follow in order. |
| Find a prior visit | The date, five star glyphs and several glass badges competed with the name and note. | The date and compact rating share a line. The break has its own line, followed by observed conditions, setup and notes. Accessibility sizes allow the note to grow. |
| Choose gear | Sort and archive settings occupied a full panel above the gear. | Compare Boards is a full-width action. Quiver options holds sorting and the archive toggle. An active archive filter can be cleared from the list. The Gear actions menu in the detail toolbar offers Archive or Unarchive for used gear and Delete for unused gear. |
| Read a trend | Statistics used the same translucent surface as controls. | Figures use larger, aligned numerals on opaque panels. Native navigation and interactive controls retain their system behavior. |

The image is a bundled, generated editorial photograph. It depicts no identified break or live conditions. The journal works offline. Existing session records, exports and backups continue to use schema V13.

## Apple design and engineering rationale

- Apple's [Materials](https://developer.apple.com/design/human-interface-guidelines/materials) guidance places Liquid Glass at the navigation and control layer. Passive cards now use opaque surfaces, which also keep contrast independent of content scrolling underneath. Standard SwiftUI navigation, sheets and menus follow the OS appearance.
- Apple's [Onboarding](https://developer.apple.com/design/human-interface-guidelines/onboarding) guidance favors an optional introduction and learning through the first task. The welcome leads to a real editable log. Skip remains available, and permission requests stay with the features that use them.
- The [Layout](https://developer.apple.com/design/human-interface-guidelines/layout) and [Typography](https://developer.apple.com/design/human-interface-guidelines/typography) guidelines informed the full-width break title, system serif headings, scalable labels and bounded reading width on iPad. The system text styles respond to Dynamic Type.
- Apple's [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility) guidance informed the tap areas, text alternatives, and light/dark contrast tests. The decorative image is hidden from accessibility services. The complete photographic button has one actionable name. Archived gear has a visible text control while the filter is active.
- Apple's [SwiftUI design walkthrough](https://developer.apple.com/videos/play/wwdc2025/323/) and [ViewThatFits](https://developer.apple.com/documentation/swiftui/viewthatfits) informed the use of native controls and adaptive content layouts. Touch feedback continues to respect Reduce Motion.

## Phone acceptance

1. Open Log in light and dark appearances. Tap the wave, choose a break and save. Reopen the takeaway from History.
2. Start a timer and return to Log. End the timer and verify the prefilled editor opens.
3. In History, open a session with a long break name. Check that the rating, note, gear and observed or modeled size describe the original surf.
4. In Quiver, open the sort icon, change the sort order and show archived gear. Clear it from the list, open a used board and choose Gear actions → Archive Gear. Cancel the confirmation and compare boards.
5. Increase text size, enable Reduce Transparency and try VoiceOver on the same tasks. Check outdoors on a real phone for legibility and ease of one-handed use.

The [versioned release record](https://github.com/enzo-prism/peak-ios/releases/tag/v3.9-build1) identifies the archive, Apple build and executed test counts. Outdoor legibility and preference require field observation.
