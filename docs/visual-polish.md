# Visual polish: progress

Work list agreed on 2026-12-07. Every motion item respects macOS Reduce Motion. An item is checked
only after it builds, `./test.sh` passes, and the preview renders look right. Items marked
"check by hand" can't be seen in an offscreen preview; see the manual checks below.

## Settings: things that look off

- [x] 1. Custom looks show a hint in the Style row: "You've made a custom look. Choosing a style replaces it."
- [x] 2. Header height follows the tallest screenshot it shows, between 150 and 280 points
- [x] 3. No empty bottom half on short tabs (done by item 7)
- [x] 4. Monochrome focus ring on tabs, choice pills, style cards, the line button, and ⓘ (check by hand)
- [x] 5. "Show up to" is a named choice: 30, 60, 120, 250, or 500 screenshots
- [x] 6. The header fades into the window instead of ending at a hard divider

## Settings: transitions

- [x] 7. The window resizes to fit each tab, keeping its top edge, animated (check by hand)
- [x] 8. The new tab slides in from the side of the tab you chose; the old one fades out
- [x] 9. The preview reacts: Size and Frame changes animate, pegs drop on with a bounce, Sway gently sways it
- [x] 10. Pointing at a look choice or style card previews it in the header; clicking keeps it
- [x] 11. The Show line / Hide line eye morphs between states
- [x] 12. More options opens and closes with an animation

## Settings: one moment of delight

- [x] 13. The header's screenshots hang up one after another each time Settings opens

## Clothesline

- [x] 14. A new screenshot hangs up with a small swing while the others make room
- [x] 15. Move to Trash drops the screenshot off the line; Put back hangs it up again
- [x] 16. Pointing at a screenshot lifts it slightly and deepens its shadow

## Sounds (added after the list)

- [x] 17. Sounds for a new screenshot (Pop), Move to Trash (Finder's Trash sound), and Put back (Bottle),
  with a Play sounds setting in General that is on by default

## Notes

- **Screenshot limit choices:** 30, 60, 120, 250, 500 instead of the planned 50, 100, 250, 500, so the
  default of 60 is one of the choices. A saved limit in between shows the nearest choice.
- **What counts as a new arrival:** a screenshot that wasn't on the line and was created within
  the last 30 seconds, or one just put back from the Trash. Screenshots revealed by changing a
  setting (limit, order, imported images, folder) appear without motion.
- **Animate the line:** the Motion toggle in General → More options is now named "Animate the
  line", since it covers arrivals, the Trash fall, and the hover lift as well as showing and hiding.
- **Window:** the window follows its content whenever the content changes height, up to the
  height of the screen. If you drag it taller, it fits again on the next change.
- **Header height:** the header follows the saved look, not a preview, so pointing at a choice
  never moves the controls under the pointer. A Large preview may be cut off at the bottom of the header.
- **Bug fixed along the way:** turning Sway off, or pointing at a swaying screenshot, didn't always
  stop the swing, because a repeating SwiftUI animation keeps running after its value stops
  changing. Sway now runs from a timeline that pauses when it's off.
- **Hover shadow:** only the shadow's color and offset change, never its blur radius, so cards
  passing under the pointer during a swipe stay cheap to draw.

## Manual checks

These need a real window and can't be seen in offscreen previews:

1. **Focus rings:** turn on System Settings → Keyboard → Keyboard navigation, open Kodi Settings,
   and press Tab. Each tab, choice, and style card should show a ring in the text color, and Space
   should choose it. There should be no second blue ring.
2. **Window resizing:** switch between Appearance, General, and Library, and open More options.
   The window should grow and shrink smoothly with its top edge still.
3. **Liquid Glass:** on macOS 26 the tab bar and line button use real Liquid Glass.
4. **Clothesline:** take a screenshot with the line open (it should swing in), move one to the
   Trash with the × button (it should fall), then click Undo (it should hang back up).
5. **Sounds:** take a screenshot with the line open (Pop), trash one (Finder's crumple), and
   click Undo (Bottle). Turning Play sounds on in Settings plays a sample.
6. **Reduce Motion:** turn it on in System Settings → Accessibility → Display. All of the above
   should happen without motion.
