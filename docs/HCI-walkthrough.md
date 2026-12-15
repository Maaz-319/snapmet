# HCI walkthrough

The home screen gives the field worker one prominent thumb-reachable action. Scan keeps the framing guide visible, Review makes the digits the visual focus, and the saved screen offers a one-tap return to the camera.

| Try | Expected result | Design check |
| --- | --- | --- |
| Open the demo, use **Try demo**, then **Scan Meter → Take photo** with Clear display | Review shows 12,345, the matched consumer, 245 kWh consumed, and one primary submit action | Recognition over recall |
| Use Glare on display | Amber text and icon ask you to check the number; tapping **Edit reading** opens a numeric keypad and edited values are flagged | Error prevention |
| Use Unreadable display | The app explains the problem, lists recovery tips, and offers Retake instead of Submit | Recovery |
| Use Unknown serial | Submit is disabled until you select a cached meter or confirm that it is unregistered | Error prevention |
| Back out of Review | The app asks before discarding an unsaved photo | User control |
| Turn on **Profile → Simulate offline**, save, and reopen the app | Pending record and photo still appear in History; switching simulation off moves it to Synced | Visibility of state |
| Tap a History item | The saved record is read-only; the stamped photo can be opened and zoomed | Consistency and integrity |

## Before the field demo

Use a physical Android 10+ device and a configured Supabase project. Compare real digital LCD/LED scans indoors and outside, try denied camera/location permissions, then confirm live capture works in airplane mode after logging in and caching meters. Save several readings offline; kill and reopen the app, then reconnect. Check that the private bucket receives only stamped images and that each reading ID has one server row. With separate reader accounts, verify readers cannot retrieve one another's readings or photos.

For the course evaluation, recruit evaluators to run the tasks independently. Record each issue's screen, heuristic, severity (0–4), and proposed fix. Measure scan-to-save time rather than assuming the 20-second target has been met.
