# CommMate Agenda

Agenda combines staff events and service appointments on one account calendar. It uses existing CommMate users, contacts, permissions and automation rules. Run the Agenda migrations, build the dashboard and public `booking` entrypoint, and reload the worker schedule. No Enterprise extension is required.

## Account switches

In Super Admin → Accounts → Edit, both switches default to off. Enable only the accounts in the pilot.

* **CommMate Agenda and public booking** unlocks scheduling. Publication is a separate choice in Settings → Agenda. Every public page, quote, availability and submission requires an active account, this switch and a published calendar. Disabling the switch returns 404 even for previously shared links. Unpublish before restoring the switch if you want links to stay unavailable.
* **CommMate local templates and booking automations** enables the account template library. Booking deliveries, guest management links and review sends also need Agenda. Existing conversation rules and Meta templates retain their own controls.

## Permissions

Administrators have full account access. Agent grants are additive and independent. The dashboard and private API enforce the same account boundaries.

| Grant | Access |
| --- | --- |
| Use Agenda · `agenda_manage` | Open Agenda, schedule and cancel personal entries, and receive bookings for assigned services. Administrators can view and schedule across the account. |
| Manage Agenda · `settings_agenda_manage` | Open Settings → Agenda to manage the catalog, prices, business opening hours, rental calendar imports, stay notices, coupons and public page. Manage your own Calendar sync. Removing a service with assignments also requires Manage Agents. |
| Manage Agents · `settings_agents_manage` | In Settings → Agents → Edit agent, choose **Agenda services** for assignments or **Agent availability** for the weekly schedule. These tabs work independently of Agenda configuration. They request only names and assignments or the time zone and shifts for the chosen account member. |
| Manage Automation · `settings_automation_manage` | Configure booking messages in Settings → Automation using the existing automation feature and permission checks. |

The Edit action and a successful single invite open the full agent page. General, Additional permissions, Agenda services and Agent availability each save independently. Tab changes preserve unsaved edits for that agent. The former `agents/:id/agenda` address redirects to the Agenda services tab.

A manager can maintain assignments and schedules while the provider lacks Use Agenda. They remain saved and unavailable for booking until the provider has access. Removing Use Agenda excludes that agent from new available times. The grant does not transfer or cancel existing appointments. Only administrators can change base roles. Delegated agent managers cannot modify their own grants.

## Set up online booking

1. In **Settings → Agenda → Public booking**, select a time zone. The initial zone comes from account reporting or UTC. Changing it reinterprets weekly working hours and keeps the absolute time of saved appointments.
2. In **Services**, choose **Appointment** or **Stay** when creating each service. Keep **Offer on the public booking page** checked for guest bookings. Uncheck it for staff-only scheduling. For appointments, enter a name and duration in minutes. Leave price blank for an unpriced meeting or enter zero to label it free. Positive prices accept either a comma or decimal point and up to two decimal places.
3. In **Settings → Agents**, give providers Use Agenda and assign their services via **Agenda services**. Use **Agent availability** on that same agent page to set the weekly schedule. Only Manage Agents can view and change individual shifts, including their own. Set account-wide hours in **Settings → Agenda → Business opening hours** with Manage Agenda. Choose any number of ordered same-day ranges for breaks. Merge adjoining ranges. A day with no ranges is closed. Existing accounts initially use provider schedules alone. Uncheck the unrestricted option to set business hours. Appointments must fit within the intersection of both schedules and can end exactly at closing. A one-off event can block a holiday or absence. Inbox hours and online presence have no effect.
4. In **Coupons**, optionally add a unique account code of 3–32 letters, digits, hyphens or underscores. Choose a whole percentage from 1 to 100 and a positive total redemption limit. Update the percentage or cap, inspect usage or deactivate the code.
5. In **Public booking**, review the suggested account address, enable booking, save and copy the URL. Addresses such as `/book/studio-aurora` use a globally unique 3–64 character slug. Reserved paths, UUIDs and another account's current or previous addresses are unavailable. Older slugs and the original UUID continue working for this account while published. Disabling booking closes all of them. Publishing defaults to off.

## Scheduling

Staff use **Agenda → New event** for ordinary events, meetings with an existing accessible client, and service appointments. A meeting needs a location or channel, for example WhatsApp, an address or a meeting link. The field records the plan. Cancel an entry to free its time. To change a time in the dashboard, cancel and create a replacement.

Customers need no login. Select one to twenty different services, a date and an available start. **Anyone available** lists distinct starts across qualified providers. When the guest enters review, the server previews the first available qualified provider in membership order, without holding the slot or spending a coupon. Confirmation rechecks that provider under the account calendar lock. If someone else booked the same slot, choose a time again and review the new name. Private appointment moves follow the same rule. Staff choosing Anyone can still use the first eligible provider available at save time. Public provider choices show a display name and an opaque selection key. Staff see the same choices within the calendars they may schedule. A personal-only scheduler can book only their own slots. One eligible provider must cover the combined duration continuously in one shift. Starts advance in 15-minute increments from opening. Every overlapping event blocks that provider. The page displays times in the Agenda zone and returns available starts only.

Enter a name and one contact method. Choose a region for WhatsApp or telephone, or select **Use email instead**. Only the selected field is submitted. **Remember my details on this device** saves those fields after confirmation for that booking page. **Forget my details** clears them. The page supports English and Brazilian Portuguese using browser language or an explicit locale such as `?locale=pt_BR`.

Each public booking or stay request stores the submitted guest name. In the same transaction, Agenda matches one account contact by exact international phone number or normalized email, creates a contact if none exists, or leaves the booking unlinked if multiple contacts match. It only fills a missing name. Confirmation returns the agreed service summary without disclosing an existing contact, contact details, other bookings, staff identities or any private link. A contact match grants no messaging authority.

## Prices, coupons and capacity

The account's `custom_attributes.billing_currency` supports USD and BRL. BRL is the fallback. Changing currencies does not convert existing amounts. Agenda stores integer cents, including the difference between blank and zero. The server adds priced items, applies at most one active code to a positive subtotal and rounds the discount half up once to the nearest cent. Free-only or unpriced selections have no coupon or amount due. Appointments retain item names, prices, duration, currency, discount and final total. Agenda collects no payments. Personal calendar subscriptions are separate from rental inventory.

Schedule, catalog and confirmation writes lock one calendar row per account. Appointment confirmation checks current publication, eligibility, shift, conflicts, submitted totals and coupon availability before inserting the booking and redeeming the coupon in the same transaction. Public stays hold inventory immediately and defer redemption to host approval. A unique public request ID prevents duplicate submissions. Previewing a discount or failing to book consumes no uses. Cancellation preserves the historical redemption count.

Public IP limits are 60 requests per minute, plus 20 price or coupon quotes, 20 private details or change requests, and eight combined booking or change submissions per five minutes. Only published pages for active accounts are available. Internal calendars, settings, assignments, contact and automation endpoints require authentication and permission.

## Production CAPTCHA

Set both existing hCaptcha settings `HCAPTCHA_SITE_KEY` and `HCAPTCHA_SERVER_KEY` for the booking host. Use HTTPS and set `FRONTEND_URL` to its trusted public origin. Booking, rescheduling, switching providers and cancelling all require successful server verification in production. Missing or partial production keys and verification outages prevent completion. Invalid challenges must be retried. Development and tests can omit both keys for offline verification. Never put the server key into the browser or logs.

## Local templates and reviews

Use **Settings → Automation → Local templates** with Manage Automation. A confirmation template appends the private management placeholder. In a public booking confirmation or reminder rule, select a template and replace the message. This copies the wording into the rule. Saving a template later leaves existing rules unchanged. The actual private URL is generated during eligible delivery.

A review template contains an HTTPS link (for example, the business’s Google Maps review URL) and a subscription label. Mark an appointment complete in Agenda after it has started. Completion sends nothing. Select a review template, verify the recipient and preview, then explicitly send once. The recipient needs a verified, accessible conversation and the subscription. The review action never runs on a timer. Independently configured booking timers continue to run at their scheduled times.

## Booking messages

1. Use **Settings → Labels** to make a subscription label available for campaigns. Use the existing contact preference workflow to record the customer's subscription.
2. In **Settings → Automation → Create Automation**, keep **Run instantly** and open the usual **Event** selector. Choose **Booking created**, **Before booking starts**, **Booking starts**, **Booking ends** or **After a booking ends**. Reminders support whole hours or days from one hour to 30 days. For example, 24 hours before a Friday 10 am booking means Thursday 10 am if the UTC offset stays the same. Timing uses elapsed time from the scheduled instant, independent of when the appointment was created. Follow-ups allow 10 minutes to 30 days after the end. Both timed options require delayed automations. Choose the subscription and one **Send message** action.
3. Use **Add Condition** for booking filters. **Booking origin** defaults to all appointments. Choose **Public booking page** or **Created by staff** to filter by the original creation path. **Selected services** matches an appointment once if it includes any selected service and matches the chosen origin. Missing or foreign service identifiers block matching. Older rules without these filters still cover all appointments.
4. When staff select a contact with one visible, verified conversation, Agenda links it automatically. For a missing or ambiguous destination, expand the appointment's message details. Verify the guest's identity, enter a conversation number, check the displayed contact and inbox and link it once for future triggers. A public name, email or phone alone never establishes a destination.
5. Eligible sends run automatically. Expand the appointment to inspect message creation or a skipped action. Missing links, changed contact bindings, lost access, missing subscription and unavailable channels each have a reason. A skipped action stays skipped except for the unlinked private confirmation below.

A conversation needs an incoming message from the contact. API and web widget conversations also require verified identity. The worker checks the account, linking member's access, contact and inbox binding, blocked state, current subscription, reply window and channel authorization at execution. Supported reply channels are WhatsApp, email, API and web widget. The worker uses the normal CommMate message pipeline.

**Booking created** runs after the transaction commits a confirmed public or staff appointment. Quotes, failed transactions, retries, ordinary calendar entries and reschedules never create a second trigger. For a private confirmation skipped solely because a conversation was missing, the first verified link can release one message before the appointment starts. This requires the original eligible rule, a confirmed booking and a current authorized destination. A stay waits for host approval. An existing successful stay confirmation suppresses a duplicate private confirmation. Other missed actions are not replayed.

The minute sweep recovers missed creation jobs and checks start and end times with their configured offsets. It catches up for at most one hour, excludes times before the rule's last update and rechecks the original due instant under lock. Deleted bookings, moved times and disabled rules invalidate stale jobs. One database transaction stores the outgoing message and a unique booking/rule receipt, allowing a failed transaction to retry safely. This guarantees one internal message per booking and rule. Provider delivery and receipts depend on the channel.

## Private guest changes

In **Booking created** or **Before booking starts**, choose **Public booking page** and select **Insert “Manage my booking” link**. The editor, stored message and staff conversation contain the placeholder `[[booking.manage]]`. Only the final authorized native WhatsApp session message or signed API inbox webhook can expand it. Email and widget replies do not support private links. Public bookings require staff to verify and link an eligible conversation once. Without that verified destination, subscription or reply permission the action is skipped. Never send the placeholder as a generic template.

There is no manual copy action, guest lookup or link on the confirmation page. Treat a received message as private. Anyone holding its link can manage only that booking without login or PIN. The signed, random capability is bound to an account, appointment, delivery and verified recipient. It expires at the appointment start or 30 days after the trigger was due, whichever comes first. Cancellation, changed recipient, a lost subscription or a changed or disabled rule prevent reuse. Unpublishing the calendar blocks guest access. Each delivery can issue a link only once. A failed external handoff may require staff to resolve the appointment.

The page removes the fragment from the address bar and uses an in-memory header. Reopen the original message to return. Opening the link changes nothing. The guest sees their submitted name, date, time zone, services and provider. They can explicitly confirm cancellation or select another available time or qualified provider, including a different provider at the same time. Revision checks and the shared calendar lock preserve the original reservation on conflicts. The booking, original duration, price and coupon stay intact after a move. Pending triggers follow the new time. Completed triggers do not repeat. Cancellation frees capacity and removes pending actions.

## Public service choices

The public page derives its tabs from the current account's catalog. A public appointment needs an eligible assigned provider. A public stay needs no staff assignment. Day-specific availability affects dates and times only. Guests see the type tabs only when both types are offered. A sole rental opens its date picker immediately. With several rentals, choose a property first. A published page with no offered services gives a localized message without booking controls. Invalid or hidden stay selections fall back to that account's current offerings. Hiding a service preserves existing reservations and internal scheduling.

## Overnight stays

In **Settings → Agenda → Services**, use **Manage Agenda** to add a **Stay**. Enter one listing per rental unit and local check-in and checkout times. Set **Maximum guests** to a positive whole number before offering the listing. Save an unfinished listing with flat pricing and the public offer turned off. Existing listings with unknown capacity stay out of both booking flows until configured. Earlier reservations keep their original details without a guessed party size.

Select **Nightly pricing** for the whole property. **Flat nightly rate** supports a blank price or an explicit zero for free stays. **Rate by number of guests** requires one nightly amount for each whole party size from one through capacity. **Base rate plus additional guests** charges the base plus the additional nightly rate for each guest above the included count. The included allowance starts at one for new configurations and can be changed. Saved allowances survive edits. Every new reservation needs an explicit guest count from one through capacity, regardless of the pricing mode. The entire property is reserved even for a single guest.

A listing keeps its identity when renamed. Create a separate listing for another unit. Service type is fixed after creation. A unit with ongoing or future reservations or blocked nights cannot be deleted.

On a mixed booking page, choose **Stay** and a listing. A stay-only page opens directly. Enter the number of guests. Appending `?stay=<service ID>` to the published booking URL preselects a listing. This is an ordinary public selection, with no guest management authority. Choose an arrival and then an available departure. One night runs from the arrival date to the following calendar date. A stay cannot be combined with other services. The charge uses the number of local nights, even over daylight saving changes. The discount applies once to the full subtotal. The public review requests a server quote. Request submission recalculates the nightly price and totals under the calendar lock, checks the rate version and rejects stale requests. The booking quote retains the guest count, pricing terms, nightly amount, currency, subtotal and any discount. Later price edits cannot reprice an existing reservation.

For staff, choose **Agenda → Appointment → Stay**. Use **Block these nights** for maintenance or owner use. A block holds inventory without a guest count and never sends booking automations. A scheduling agent can manage their own entries. Administrators and staff who have both Use Agenda and Manage Agenda can see and manage shared property reservations. Provider hours, shift counts, service assignments and personal calendar feeds are independent of property availability.

The listing's stable service ID is the inventory key on `agenda_events.stay_service_id`. New bookings and moves lock the same account calendar, check the full interval for overlaps and commit atomically. Checkout-day arrival is possible when the previous stay ends by the next check-in. The appointment start and end triggers map to check-in and checkout. A verified private management link lets the guest request new dates with the same listing, guest count, night count, rate and coupon, or cancel the reservation.

### Import unavailable nights

In **Settings → Agenda → Services**, open **Import unavailable nights** for the relevant stay. With Manage Agenda, add either or both private iCalendar links for that exact unit. Use the original Airbnb calendar export or the Booking.com extranet export where available. Check the selected unit before saving. Never paste a private calendar link into chat, a ticket or a shared document.

Agenda reads the calendar after saving, then checks at the top of each hour using the scheduled jobs queue. **Refresh now** requests another read. Source updates and queue delays can make availability stale. The page shows each source’s last successful import, upcoming periods and conflicts. **Replace link** keeps the previous dates until a successful import. **Remove** disconnects the source and releases only its own restrictions. Other imports, local reservations, requests and maintenance still apply.

Only all-day start and exclusive checkout dates are saved. Dates use the Agenda time zone and the unit’s check-in and checkout times. Cancelled and transparent events are ignored. A valid empty calendar clears its own restrictions. A failed or unsupported snapshot keeps the previous dates and displays an error. No local bookings, prices or guest information are sent to either platform. There is no property export URL. An imported overlap preserves the local entry and prevents approval until resolved. Even a manually placed external block can look like a conflict because imports carry no customer identity. Review both calendars before acting.

The server requires Active Record encryption for private links. Use the original HTTPS export from the supported Airbnb .com calendar path or the ical.booking.com v1 export. Redirects, private network destinations, unsupported hosts and partial responses are rejected. The importer allows up to 512 KiB, 2,000 events and 15 seconds per request. Timed events, recurrence and ambiguous revisions are unsupported. Protect encrypted database backups, redact request bodies and disable URL query capture on any tracing or proxy layer. Keep the worker’s scheduled jobs queue running.

### Host review

Public stays enter Agenda as provisional requests. The hold blocks the entire unit locally. A request has no scheduled booking messages, calendar publication or coupon redemption. The host reviews the agreed quote, guest count and contact in the amber request list in **Agenda**. Administrators and staff with both **Use Agenda** and **Manage Agenda** can decide.

1. Check external availability and block the dates manually on Airbnb, Booking.com and any other channels in use. The app cannot verify these external steps.
2. Check the acknowledgment and confirm once. Agenda rechecks the hold, preserves the agreed amount and redeems the coupon atomically. Booking created runs from this confirmation. A changed or exhausted coupon keeps the request pending. Discuss new terms with the guest before releasing it.
3. Decline to release a hold. Notify the guest manually and reconcile any external blocks yourself. Holds have no automatic expiry. A request whose arrival has passed can only be declined. An internal staff reservation is confirmed directly.

A guest date change places the proposed dates on hold while the confirmed reservation remains in force. Approving moves the original booking without another redemption. Declining releases just the proposal. Canceling the original also clears the proposed dates. Coordinate releasing old external dates manually after approval. A guest who needs a different length of stay should contact the host.

### Transactional WhatsApp

In **Settings → Agenda → Stay messages**, select a native WhatsApp inbox you can access and a campaign subscription label. The guest can explicitly opt in for this request. The checkbox is never remembered. Email remains available for manual replies. The service requires an exact matching unblocked contact, the label and one previously inbound conversation bound to the same number and inbox. This never grants private management access. A separate authorized booking automation is required for that link.

The receipt acknowledges review. A separate message confirms approval. Inside the reply window, the account language determines the generic text. Outside the window, select distinct approved utility templates for receipt and confirmation. Use fixed body text only, with no links or variables. Verify each template’s wording and language. Disabled or missing configuration, missing consent or subscription, changed recipients and missing templates require manual attention. Check the status in the booking card. Reconcile unknown delivery in the inbox before any manual retry. A provider accepting a message does not prove delivery to a handset.

The local preview uses synthetic records, paused rules and no connected WhatsApp sender. Tests replace the provider client. Never configure real channels or external calendars for the preview.

## Personal calendar sync

Open **Settings → Calendar sync** in the selected account. Effective **Manage Agenda** is required even for an individual subscription. Use Agenda and Manage Agents alone give no access. An administrator can set up only their own calendar. Every read or update checks membership and current permission. Losing Manage Agenda deletes that membership's subscription and Google credentials. Restoring permission requires fresh setup.

Both methods share only assigned service appointments with generic titles, opaque event identifiers and UTC start and end times. The calendar app converts instants to its local time, including daylight saving changes. Moving an appointment keeps its event identifier for that provider. Cancelled and reassigned appointments disappear on refresh. Customer records, notes, services, links, meetings and personal events stay out of the feed. Edits in the external calendar have no effect in Agenda.

### iPhone

Enable the private subscription and copy its URL into [Apple Calendar](https://support.apple.com/guide/iphone/use-multiple-calendars-iph3d1110d4/27/ios/27). The calendar app controls refresh frequency. Anyone holding this URL can see the exported times. Never paste it into analytics, chat, screenshots, browser history or a public calendar. Use **Replace URL** if exposed, then resubscribe. Use **Revoke subscription** and remove the calendar on the device to disconnect. Already downloaded copies can remain.

Use a device-reachable HTTPS `FRONTEND_URL`. Localhost is suitable only for a local fetch. Suppress query strings for `/agenda/subscription.ics` in proxy and access logs, monitoring and tracing. Rails filters the token. Never cache this response or the authenticated link action.

### Google Calendar

[Google's desktop URL option](https://support.google.com/calendar/answer/37100?hl=en) describes published calendars. Keep the private iCalendar URL out of that flow. The separate Google connection uses only [calendar.app.created](https://developers.google.com/workspace/calendar/api/auth). It creates a secondary Agenda calendar without reading the user's other calendars.

Enable the Calendar API in a dedicated Google project and set the web OAuth client's authorized JavaScript origin to the trusted HTTPS `FRONTEND_URL`. Configure `AGENDA_GOOGLE_CLIENT_ID`, `AGENDA_GOOGLE_CLIENT_SECRET` and Rails Active Record encryption. The page reports unavailable until configured. Each agent opts in through the Google popup. A scheduled worker checks every five minutes. **Disconnect** removes the local credentials. Remove the secondary calendar and revoke the app in Google account permissions to remove retained access and copies. The local test environment uses simulated Google responses and no real calendar.

## Source and tests

- `config/routes/agenda.rb`, `app/controllers/api/v1/accounts/agenda/` and `app/controllers/public/bookings_controller.rb` define the public and private routes.
- `app/models/agenda/`, `app/services/agenda/`, `app/validators/agenda/` and `app/jobs/agenda/` own the domain and delivery logic.
- `app/javascript/dashboard/routes/dashboard/agenda/`, `app/javascript/dashboard/routes/dashboard/settings/agenda/` and `app/javascript/shared/agenda/` contain the calendar, settings and booking interface.
- Run `bundle exec rspec spec/requests/agenda*rb spec/jobs/agenda spec/services/agenda` against an isolated PostgreSQL test database. Concurrency tests use separate committed database connections.
- Run `pnpm exec vitest run app/javascript/dashboard/routes/dashboard/settings/agenda/AgendaSettings.spec.js app/javascript/shared/agenda/BookingPage.spec.js app/javascript/dashboard/routes/dashboard/settings/automation/AutomationRuleForm.spec.js` for the interface.
