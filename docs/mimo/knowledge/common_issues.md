# Common issues and safe guidance

Source of truth: current Flutter screens, authenticated support diagnostics, and app-guide entries.

- Login/session failure: use the visible recovery/sign-in flow and never ask for a PIN, OTP, password or card data in chat.
- Address failure: confirm the address belongs to the signed-in customer and has the required Basmaya fields. Location permission is distinct from saved address validity.
- Notifications: check application notification permission and battery restrictions, then refresh the authenticated device registration. Do not promise delivery merely because local permission is enabled.
- Slow/frozen app: retry the current action, check connectivity and update to the current release. Preserve entered data where possible; escalate with exact steps and timestamps if repeatable.
- Image upload: verify photo/camera permission, supported content and connectivity. Mimo cannot see an image unless the server/tool explicitly processes it; it should ask for a description.
- No speech recognition: explain permission, recognizer/language/browser availability separately. Text chat remains available; do not claim offline voice support.
- Product/fee/ETA unavailable: say the live source is unavailable and avoid replacing it with a remembered number.
- Support escalation: diagnose using only the authenticated user's records, ask permission, attach only the relevant active order/ride/service and user-provided files, then show the actual ticket number/state.

