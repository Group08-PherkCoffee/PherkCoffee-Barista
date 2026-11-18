    # PherkCoffee Sprint 2 Development Specification

    > The implemented local setup, review credentials, safe reset command, and
    > end-to-end demo are in [docs/sprint2-implementation.md](docs/sprint2-implementation.md).

    **Project** Group08_PherkCoffee · **Sprint** SCRUM Sprint 2 · **Jira snapshot** 12 November 2026 (Phnom Penh)

    ## 1. Sprint outcome and scope

    Deliver a working mobile-friendly loyalty MVP on a shared review server and database. A customer can browse at least three cafés, join a café, display their membership QR, earn points on a cashier-recorded purchase, and spend points through a one-time reward QR that the cashier confirms. An owner can configure earning and rewards, then verify the resulting activity on the dashboard. Every balance, transaction, reward, and staff action is scoped to a café.

    This specification covers **11 stories, one task, and 37 subtasks**. Jira supplies the scope and acceptance criteria. The database design starts from the MySQL/InnoDB SQL attached to the earlier schema ticket. The REST routes, defaults, migrations, and implementation choices below are proposed contracts for Sprint 2. Use the team's existing client and backend frameworks. “Client” means the customer, cashier, or owner interface of the review build.

    The Sprint 2 review build includes seeded cafés and staff accounts, integrated testing, and a rehearsable earn-and-redeem flow. Café registration, staff administration, the owner's detailed transaction records, subscription display, formal user acceptance testing, and final deployment verification are tracked in Sprint 3. The existing subscription table stays in the schema. Payment collection, transaction reversals, point transfers, point expiry, and offline transaction processing are outside Sprint 2.

    Sources [Sprint 2 Jira work](https://rithhhh.atlassian.net/issues/?jql=project%20%3D%20SCRUM%20AND%20sprint%20%3D%2035) · [Schema and SQL attachment](https://rithhhh.atlassian.net/browse/SCRUM-74) · [Sprint 3 deployment and verification](https://rithhhh.atlassian.net/browse/SCRUM-75)

    ## 2. Users, permissions, and screens

    | Role | Screens and actions | Access rule |
    |---|---|---|
    | Customer | Register, sign in/out, browse café cards and details, join, show member card, view balance/history, browse rewards, show reward QR | Own account and membership for the selected café. Café cards expose public café information. A signed-in non-member can browse active rewards and gets a join prompt before requesting a redemption. |
    | Cashier | Sign in/out, select an authorized café, scan member QR or enter member ID, record a purchase, scan and confirm a reward QR | A `staff` row for the target café with role `staff`. Staff may see the minimum member details needed to identify the purchase. |
    | Café owner/manager | Sign in/out, select an authorized café, configure points, create/edit/pause/resume rewards, view dashboard | A `staff` row for the target café with role `manager`. Proposed MVP permission: managers can also perform cashier actions at their own café. |

    Resolve the signed-in account on the server. Check the relevant membership or staff row for every protected café route, even when the client has already checked it. Derive the actor from the session and never accept a client-supplied actor ID, balance, awarded points, or redemption cost. An account can have different relationships to different cafés. Changing cafés clears the previous membership, scan result, pending form data, and cached dashboard. Cache keys for private data include account and café.

    Every data screen shows loading, a usable empty state, and a retry or error state. Keep actions disabled while submitting, but rely on server constraints for duplicates. On a failed QR scan show a clear error and allow another scan. Keep the manual **member ID** input available when camera access is denied. Use manual member ID for membership lookup. SCRUM-40 still mentions phone search, while the current parent story specifies QR or ID.

    ## 3. System structure and shared configuration

    ```mermaid
    flowchart TD
        C["Customer screens"] --> API["Loyalty API"]
        S["Cashier screens"] --> API
        O["Owner screens"] --> API
        API --> AUTH["Session and café access"]
        API --> LOYALTY["Membership, purchase, and reward services"]
        AUTH --> DB["MySQL / InnoDB"]
        LOYALTY --> DB
        API --> READ["History and dashboard queries"]
        READ --> DB
    ```

    Keep transaction logic in backend services. Use one DB connection per transaction and apply schema migrations from a versioned migration directory. The client consumes the same API in local, test, and shared review environments. Keep a checked-in environment template with example variable names for database connection, client/API origin, session settings, environment, and reward QR lifetime. Use HTTPS in the shared review environment and test camera access on the intended demo device and browser or app runtime.

    ### Proposed defaults

    | Decision | Sprint 2 contract |
    |---|---|
    | Currency and amounts | Use USD for the review. The API accepts integer cents and stores purchase totals in the existing `DECIMAL(10,2)` column. Parse and calculate without binary floating-point money math. |
    | Earning rule | Store a positive whole-number points-per-dollar rate and a rounding mode of `FLOOR` or `HALF_UP`. Seed 1 point per dollar with `FLOOR`. For example, $4.75 earns 4 points with `FLOOR` and 5 with `HALF_UP`. Apply rounding once after multiplying cents by the rate and dividing by 100. Reject amounts or results outside storage limits. |
    | Zero-point purchase | Record a valid purchase that rounds to zero. Update neither balance nor ledger because the baseline ledger disallows zero deltas. Show “0 points earned” in the cashier result. |
    | Member QR | Encode a café membership's opaque public ID with a member-code prefix. Show the same ID in text for manual entry. The code identifies a membership and grants no authorization. |
    | Reward QR | Encode a separate cryptographically random bearer token with a reward-code prefix. Persist a unique token hash, store times in UTC, and expire the request after a proposed five minutes. Generate a fresh code on a new request. Multiple outstanding codes remain subject to expiry, the current balance, and one confirmation per code. |
    | Reward price or availability changes | Store a cost and name snapshot on the request. Reject confirmation if the current reward cost differs or the reward is paused. Prompt the customer to refresh and request a fresh code when eligible. Show confirmed history using the saved snapshot. |
    | Times | Store and exchange UTC timestamps. Display timestamps in the client's local time and use an explicit timezone when documenting review results. |

    ## 4. Database and migrations

    ### 4.1 Baseline and required changes

    Use [SCRUM-74](https://rithhhh.atlassian.net/browse/SCRUM-74) as the migration baseline. Its SQL defines nine tables, composite café relationships on purchases and redemptions, a cached membership balance, and a signed points ledger. The attached seed has two cafés, placeholder password hashes, and sample purchase/redemption statements that add rows on rerun. Separate those examples from migrations and use controlled seed fixtures.

    | Table | Sprint 2 responsibilities and changes |
    |---|---|
    | `cafes` | Café name and public details. Use stable identifiers for demo seed upserts. |
    | `accounts` | Unique normalized email, display name, and password hash. Normalize existing emails before relying on uniqueness and report any collisions for resolution. |
    | `staff` | Café-account assignment and role. Keep unique `(cafe_id, account_id)` and the existing staff/café key. |
    | `memberships` | One row per customer and café. Keep unique `(cafe_id, account_id)` and `(membership_id, cafe_id)`. Add a unique opaque `public_member_id`. Backfill existing members before requiring it. |
    | `cafe_earning_rules` | New table with one row per café, a positive rate, rounding mode, and update time. Seed a rule for each review café. Store the applied rule or a calculation snapshot on each new purchase. |
    | `purchases` | Keep the scoped membership and cashier references. Add a normalized receipt reference unique per café and store awarded points, including zero, for deterministic replay. Require cashier identity and receipt reference on new API writes. |
    | `rewards` | Keep positive points cost and active flag. Use active/inactive state for pause/resume. Preserve confirmed redemption references when the reward changes. |
    | `redemption_requests` | New table for the single-use QR lifecycle. Store unique token hash, café, membership, reward, cost/name snapshot, creation, expiration, and nullable consumption time. Constrain membership and reward to the same café with composite keys. |
    | `redemptions` | Keep positive points used. Add a unique request reference, café-scoped cashier identity, and reward name snapshot. Persist staff identity for new confirmations. |
    | `points` | Append signed ledger deltas. Use unique nullable purchase and redemption references to prevent duplicate entries for each source. Strengthen source FKs to bind the transaction, café, and membership together. Enforce source/type consistency and index café, membership, timestamp, and ID for history reads. |
    | `subscriptions` | Retain the existing schema. Sprint 2 needs no subscription UI or billing integration. |
    | Session storage | Use the repository's session provider or an expiring server-side session store. Keep sessions separate from demo seed data. |

    ### 4.2 Migration order and invariants

    1. Capture the existing schema and test migrations on a clean database and a disposable copy of representative data. Check for duplicate receipts or source entries where identifiers already exist, cross-café rows, and balances that differ from ledger totals.
    2. Add new tables, columns, and indexes. Backfill public member IDs and required defaults. Where historical rows lack cashier identity, request IDs, or receipt references, preserve them under documented legacy rules. Apply mandatory validation to new writes. Tighten migrated constraints only once the existing data satisfies them.
    3. Apply scoped foreign keys and uniqueness constraints after validation. MySQL DDL can commit independently, so make changes in small versioned migrations and document how to resume or restore the review environment after a failed step.
    4. After each transaction, `memberships.points_balance` must equal the sum of that membership's ledger deltas and must stay nonnegative. A nonzero award or redemption has exactly one ledger entry. A denied operation writes no financial state.
    5. Add a read-only reconciliation query for the review build. It reports mismatched balances, duplicate ledger sources, and cross-café links. Run it after seeding and after concurrency checks. Investigate mismatches before demo sign-off.

    ## 5. API contract

    Proposed base path `/api/v1`. Use JSON with opaque/public IDs where clients pass identifiers. The routes below define shared contracts. Equivalent routes in the existing repo can be used if their permissions, inputs, and behavior match.

    | Method and path | Actor | Inputs and successful response |
    |---|---|---|
    | `POST /accounts` | Public | Name, email, password. Returns account ID and display name with `201`. |
    | `POST /sessions`, `GET /me`, `DELETE /sessions/current` | User | Start session, return current user and café roles, or revoke the current session with `204`. |
    | `GET /cafes`, `GET /cafes/{cafeId}` | Public | List and detail fields for public café cards. Return an empty list when appropriate. |
    | `POST /cafes/{cafeId}/membership` | Customer | Joins the café and returns the membership, member ID, and balance. First creation returns `201`. A repeat or concurrent join returns the same membership with `200`. |
    | `GET /cafes/{cafeId}/membership` | Customer | Own member ID, QR payload, and balance. Return a join state on the client when membership is missing. |
    | `POST /cafes/{cafeId}/members/lookup` | Cashier | Member QR payload or manual member ID. Returns only the scoped member identifier and display name. |
    | `GET /cafes/{cafeId}/earning-rule`, `PUT /cafes/{cafeId}/earning-rule` | Owner | Read or replace rate and rounding mode. |
    | `POST /cafes/{cafeId}/purchases` | Cashier | Member ID, amount in cents, receipt reference. Returns receipt, awarded points, and transaction ID. Identical retries return the original result with `200`. |
    | `GET /cafes/{cafeId}/membership/activity` | Customer | Returns balance and newest-first earned/redeemed entries from a consistent snapshot. Include a cursor based on timestamp and ID for additional pages. |
    | `GET /cafes/{cafeId}/rewards` | Customer | Active rewards, price, and eligibility for the current membership. Return `JOIN_REQUIRED` eligibility for a non-member. |
    | `GET /cafes/{cafeId}/manage/rewards`, `POST /cafes/{cafeId}/manage/rewards`, `PATCH /cafes/{cafeId}/manage/rewards/{rewardId}` | Owner | List active and paused rewards, create, or update name, description, positive cost, and active state. |
    | `POST /cafes/{cafeId}/redemption-requests` | Customer | Reward ID. Returns QR payload, expiry, and server time on eligibility. Leaves the ledger and balance untouched. |
    | `POST /cafes/{cafeId}/redemption-preview`, `POST /cafes/{cafeId}/redemptions` | Cashier | Token in the body. Preview shows matching reward and cost. Confirmation returns redemption ID and points spent after commit. |
    | `GET /cafes/{cafeId}/dashboard` | Owner | Returns member count, recorded purchase count, points issued, and confirmed redemption count. |

    Return validation errors with a stable code, human-readable message, and field errors where applicable. Use `400` for malformed requests, `401` for invalid or expired sessions, `403` for a disallowed role, `404` for a missing or out-of-scope resource, `409` for business conflicts, and `410` for expired codes at the issuing café. Use the same public error for an unknown or wrong-café token. Example business codes include `DUPLICATE_EMAIL`, `RECEIPT_CONFLICT`, `INSUFFICIENT_POINTS`, `REWARD_CHANGED`, `REWARD_UNAVAILABLE`, and `QR_ALREADY_USED`. Never include raw tokens, password fields, stack traces, or other cafés' data in responses or logs.

    ## 6. Transaction flows

    ### 6.1 Award points from a purchase

    1. Cashier selects the café and resolves the member by QR or manual ID. Validate the cashier's café role, the membership, positive amount, and receipt reference on the server.
    2. Normalize the receipt reference consistently, for example trim and uppercase using one defined locale-independent rule. Look up or claim the café's unique receipt key within the transaction.
    3. For a saved receipt with the same member and amount, return the original purchase ID and awarded points. For a different member or amount, return `RECEIPT_CONFLICT`. A unique-key race must resolve through a fresh read of the committed purchase before deciding which response to return.
    4. Lock the membership row before a new balance write. Read the café's current earning rule, calculate the award, and store the rule used with the purchase. Insert the nonzero ledger delta and update the balance within the same transaction. Roll back on failure and return success only after commit.
    5. Refresh customer balance/history from the server after completion or when the customer returns to the screen. A change to the earning rule affects subsequent purchases only.

    ### 6.2 Issue, scan, and confirm a reward QR

    ```mermaid
    sequenceDiagram
        participant C as Customer
        participant A as Loyalty API
        participant D as Database
        participant S as Cashier
        C->>A: Request QR for selected reward
        A->>D: Check eligibility and store expiring request
        A-->>C: Return QR and expiry
        C-->>S: Show reward QR
        S->>A: Scan and preview
        A-->>S: Return reward and cost
        S->>A: Confirm redemption
        A->>D: Validate and commit deduction, ledger, and QR use
        A-->>S: Return confirmation
        C->>A: Refresh balance and history
    ```

    Preview validates the token, café, current availability, and expiry and performs no writes. Confirmation starts a transaction, locks the request, reward, and membership rows in that order, and rechecks café, validity, unused state, reward availability and cost, and current balance. Decrement the balance only when enough points remain. Insert the redemption, append its negative ledger entry, and mark the request consumed together. Only one concurrent confirmation can commit. If the connection drops after commit, a retry must never charge again. Return the prior confirmation reference when safe to disclose to the authorized cashier so they can distinguish “already confirmed” from a failed transaction.

    Show the customer an expiry countdown based on server time and a way to generate a fresh code. A scan alone must never trigger a deduction. The cashier hands over the reward after confirmed success.

    ### 6.3 Dashboard definitions

    Use the selected café on every aggregate. Count memberships, committed purchase rows including zero-point purchases, positive `earned` ledger deltas, and confirmed redemption rows. Run independent aggregates or pre-aggregate before joining to avoid multiplying rows. Return zero for each empty metric. The total issued remains unchanged when points are redeemed.

    ## 7. Jira implementation checklist

    Each subtask below has an implementation or verification target. Parent ticket criteria remain the acceptance baseline. Estimates and assignees stay in Jira.

    ### [SCRUM-7](https://rithhhh.atlassian.net/browse/SCRUM-7) · Customer registers an account and joins a café loyalty program

    - [SCRUM-34](https://rithhhh.atlassian.net/browse/SCRUM-34) · Build registration, café cards, café details, and the join action. Cover loading, validation, and an empty café list.
    - [SCRUM-35](https://rithhhh.atlassian.net/browse/SCRUM-35) · Persist accounts and café-specific memberships. Return the existing membership for repeated joins and initialize new balances to zero.
    - [SCRUM-36](https://rithhhh.atlassian.net/browse/SCRUM-36) · Verify invalid or duplicate registration, concurrent joins, and separate member IDs and balances across cafés.

    ### [SCRUM-12](https://rithhhh.atlassian.net/browse/SCRUM-12) · User logs in and logs out

    - [SCRUM-28](https://rithhhh.atlassian.net/browse/SCRUM-28) · Build the sign-in form with invalid-credentials and submission states.
    - [SCRUM-29](https://rithhhh.atlassian.net/browse/SCRUM-29) · Implement server-side authentication, role-aware entry points, and protected page/API checks.
    - [SCRUM-30](https://rithhhh.atlassian.net/browse/SCRUM-30) · Revoke the current session on logout and verify protected access fails with the old session.

    ### [SCRUM-14](https://rithhhh.atlassian.net/browse/SCRUM-14) · Customer displays membership QR code

    - [SCRUM-37](https://rithhhh.atlassian.net/browse/SCRUM-37) · Generate an opaque public member ID and encode it with the member QR prefix.
    - [SCRUM-38](https://rithhhh.atlassian.net/browse/SCRUM-38) · Show the selected café, QR, manual member ID, and missing-membership state.
    - [SCRUM-39](https://rithhhh.atlassian.net/browse/SCRUM-39) · Verify that a real scan resolves the correct member and that another café cannot resolve it.

    ### [SCRUM-15](https://rithhhh.atlassian.net/browse/SCRUM-15) · Staff finds a customer by QR code or ID

    - [SCRUM-40](https://rithhhh.atlassian.net/browse/SCRUM-40) · Build camera scanning and manual member-ID entry. Verify camera denial offers manual lookup.
    - [SCRUM-41](https://rithhhh.atlassian.net/browse/SCRUM-41) · Resolve the member QR or ID through a cashier-only café-scoped endpoint. Return minimal member details.
    - [SCRUM-42](https://rithhhh.atlassian.net/browse/SCRUM-42) · Verify malformed input, unknown IDs, a reward QR supplied as a member QR, and wrong-café access.

    ### [SCRUM-16](https://rithhhh.atlassian.net/browse/SCRUM-16) · Café owner configures points earning rate

    - [SCRUM-43](https://rithhhh.atlassian.net/browse/SCRUM-43) · Show current rate and rounding mode with input guidance and validation errors.
    - [SCRUM-44](https://rithhhh.atlassian.net/browse/SCRUM-44) · Validate and persist the café earning rule and store the applied calculation on each new purchase.
    - [SCRUM-45](https://rithhhh.atlassian.net/browse/SCRUM-45) · Verify whole and fractional amounts, halfway rounding, zero-point awards, and historical awards after a rule change.

    ### [SCRUM-17](https://rithhhh.atlassian.net/browse/SCRUM-17) · Staff records a purchase and awards points

    - [SCRUM-46](https://rithhhh.atlassian.net/browse/SCRUM-46) · Build the purchase form with selected member, amount, and receipt reference. Show the server-calculated award.
    - [SCRUM-47](https://rithhhh.atlassian.net/browse/SCRUM-47) · Commit the purchase, earned delta, and balance change in one transaction.
    - [SCRUM-48](https://rithhhh.atlassian.net/browse/SCRUM-48) · Enforce café-scoped receipt uniqueness. Verify identical retries replay and altered data conflicts.
    - [SCRUM-49](https://rithhhh.atlassian.net/browse/SCRUM-49) · Verify balance math, rollback, concurrent submissions, and role/café isolation.

    ### [SCRUM-18](https://rithhhh.atlassian.net/browse/SCRUM-18) · Customer views points balance and history

    - [SCRUM-50](https://rithhhh.atlassian.net/browse/SCRUM-50) · Build the selected café's balance and dated activity view with zero and empty states.
    - [SCRUM-51](https://rithhhh.atlassian.net/browse/SCRUM-51) · Read balance and history in one consistent snapshot. Paginate using a deterministic timestamp/ID cursor.
    - [SCRUM-52](https://rithhhh.atlassian.net/browse/SCRUM-52) · Verify earned and redeemed entries update consistently, including after refresh and café switching.

    ### [SCRUM-19](https://rithhhh.atlassian.net/browse/SCRUM-19) · Café owner manages rewards

    - [SCRUM-53](https://rithhhh.atlassian.net/browse/SCRUM-53) · Build owner reward listing, create/edit forms, and pause/resume controls.
    - [SCRUM-54](https://rithhhh.atlassian.net/browse/SCRUM-54) · Validate owner access, reward fields, positive integer cost, and café scope. Preserve historical redemption details.
    - [SCRUM-55](https://rithhhh.atlassian.net/browse/SCRUM-55) · Verify pause/resume, changes to reward cost, invalid values, and attempts by a cashier or wrong-café owner.

    ### [SCRUM-20](https://rithhhh.atlassian.net/browse/SCRUM-20) · Customer browses rewards and points requirements

    - [SCRUM-56](https://rithhhh.atlassian.net/browse/SCRUM-56) · Build the selected café's reward list and details, including a points requirement and empty state.
    - [SCRUM-57](https://rithhhh.atlassian.net/browse/SCRUM-57) · Fetch active rewards and server-derived eligibility against the selected café balance.
    - [SCRUM-58](https://rithhhh.atlassian.net/browse/SCRUM-58) · Verify sufficient, insufficient, and exact points, paused rewards, and the non-member join prompt.

    ### [SCRUM-21](https://rithhhh.atlassian.net/browse/SCRUM-21) · Staff confirms a reward redemption

    - [SCRUM-59](https://rithhhh.atlassian.net/browse/SCRUM-59) · Build cashier scan, preview, confirmation, and success or recovery states.
    - [SCRUM-60](https://rithhhh.atlassian.net/browse/SCRUM-60) · Recheck token, reward, and funds under transaction locks and deduct points atomically.
    - [SCRUM-61](https://rithhhh.atlassian.net/browse/SCRUM-61) · Persist request consumption, redemption, and the unique ledger source. Recover safely on repeated confirmation.
    - [SCRUM-62](https://rithhhh.atlassian.net/browse/SCRUM-62) · Verify insufficient points, expiry, wrong café, paused or repriced reward, duplicate scans, and simultaneous confirmations.
    - [SCRUM-89](https://rithhhh.atlassian.net/browse/SCRUM-89) · Build the customer's QR request and display, with expiry, refresh, and a prompt to show the code to staff. Verify a request never deducts points.

    ### [SCRUM-22](https://rithhhh.atlassian.net/browse/SCRUM-22) · Café owner views loyalty statistics

    - [SCRUM-63](https://rithhhh.atlassian.net/browse/SCRUM-63) · Document the four metric definitions and how seeded purchases and redemptions affect them.
    - [SCRUM-64](https://rithhhh.atlassian.net/browse/SCRUM-64) · Implement café-scoped aggregates and verify that joins cannot inflate counts.
    - [SCRUM-65](https://rithhhh.atlassian.net/browse/SCRUM-65) · Build dashboard cards with loading, zero, and error states.
    - [SCRUM-66](https://rithhhh.atlassian.net/browse/SCRUM-66) · Verify dashboard totals against fixtures and after a complete customer/cashier run.

    ### [SCRUM-88](https://rithhhh.atlassian.net/browse/SCRUM-88) · Database Migration

    Apply the versioned changes in §4, provide repeatable review seed data, and have a second teammate verify clean setup and the shared environment. This task blocks the purchase workflow in [SCRUM-17](https://rithhhh.atlassian.net/browse/SCRUM-17).


    ## 8. Shared review environment and delivery

    ### 8.1 Seed and reset

    - Seed at least three fake cafés. Give Café A and Café B different rates or rewards and create a customer with separate memberships in both. Keep a third café empty of transactions to verify its zero dashboard. Include another account with no memberships for join checks, and use a fresh email for registration checks.
    - Create review-only customer, cashier, and owner accounts with valid hashes generated by the app's normal password hashing path. Seed staff in at least two cafés to test both authorized and wrong-café scans. Share review credentials through the team's agreed channel. Keep secrets and raw session or QR tokens out of source control, test output, and demo slides.
    - Seed points and history through the same write services or equivalent transactional fixtures, with stable receipt and redemption identifiers. Running the seed twice must produce the same fixture records, balances, and totals. Provide a separate reset command restricted to the disposable review/test database.
    - Provide a reproducible setup sequence covering dependencies, environment configuration, migrations, seed, client/API start commands, and health checks. Document the review URL and which account exercises each role. Verify from a second device against the same API and database used for the milestone.

    ### 8.2 Implementation order and integration gates

    | Gate | Work | Evidence |
    |---|---|---|
    | 1. Shared foundation | Agree on the API and proposed defaults, run migrations, seed review accounts/cafés, and wire sign-in and café scope. | A teammate can set up a clean database and sign in as customer, cashier, and owner on the shared build. |
    | 2. Earn points | Connect join, member card, cashier lookup, earning rule, purchase write, and customer activity. | A valid receipt awards the expected points. A retry leaves a single purchase and one nonzero ledger entry. |
    | 3. Redeem points | Connect owner reward management, customer catalog and QR request, and cashier confirmation. | A valid QR deducts once, an invalid confirmation writes nothing, and another café's balance is unaffected. |
    | 4. Review readiness | Finish dashboard, run regression and concurrency tests, reset demo data, and rehearse on separate devices. | Dashboard reconciles with transactions, the team can reproduce the demo, and results are linked in Jira. |

    For the six-person team, three pairs can work in parallel on customer screens, cashier/transaction services, and owner screens/data/integration. Agree on payloads before splitting work. Merge in vertical slices and review the generated code at the database transaction and permission boundaries. Each pull request references its Jira item and includes verification evidence. Run migrations, unit and integration tests, and the client build in CI or document the equivalent local commands if CI is pending.

    ### 8.3 Authentication and operational checks

    Use the existing framework's password hashing and session facilities. If the project lacks a session implementation, use a maintained password hashing library and expiring server-side sessions, with HttpOnly and Secure cookies for a web client. Apply CSRF protections for cookie-authenticated mutations and an explicit origin allowlist if the client and API use different origins. A native client should use its platform's secure credential storage. Logout revokes the current session. Rate-limit sign-in and QR lookup endpoints. Treat session credentials and reward QR payloads as secrets.

    Add liveness and database readiness checks that disclose only health status. Log the request correlation ID, route, outcome, café identifier where appropriate, and committed transaction IDs. Keep credentials, tokens, account contact details, and connection strings out of logs. Document how to reset the demo database and restore the last working review deployment.

    ## 9. Test and acceptance plan

    Unit-test money and rounding rules, QR type/expiry parsing, and state validation. Run transaction and concurrency tests against MySQL using separate connections and controlled fixtures. Run the UI smoke test across customer and cashier devices and verify the owner view from the same data. Record result, environment, test data, and evidence against the linked Jira item.

    | Case | Work item | Pass condition |
    |---|---|---|
    | T01 · Session and permissions | SCRUM-12 | Valid sessions open permitted screens. Wrong credentials fail. Logout invalidates the session. Direct API requests with a wrong role or café are denied. |
    | T02 · Signup and joining | SCRUM-7 | Three cafés render and open the matching details. Invalid or duplicate accounts fail. Two concurrent joins for the same café return one membership. Joining another café produces a distinct ID and zero initial points. |
    | T03 · QR/member lookup | SCRUM-14, SCRUM-15 | A real scan and manual ID resolve the same scoped membership. Malformed input, wrong QR type, unknown member, and wrong-café lookups disclose no private data. Camera denial offers the manual path. |
    | T04 · Earning calculation | SCRUM-16, SCRUM-17 | $4.75 at 1 point per dollar earns 4 or 5 depending on the mode. A zero award creates a purchase and no ledger delta. Changing the earning rule leaves older purchases intact. |
    | T05 · Duplicate receipts and rollback | SCRUM-17 | Concurrent identical submissions leave one purchase and one award. Changing member or amount on that receipt causes a conflict. The same receipt can be used at another café. An injected pre-commit failure leaves no partial financial write. |
    | T06 · Balance and history | SCRUM-18 | A fresh member sees zero/empty. Purchases and redemptions appear in chronological order with matching balance after refresh. Switching cafés shows the correct independent history and balance. |
    | T07 · Reward management and catalog | SCRUM-19, SCRUM-20 | An owner can save, edit, pause, and resume their own reward. Invalid costs and unauthorized changes fail. Paused rewards disappear from customer results and cannot be newly requested. Eligibility includes the exact-balance case. |
    | T08 · QR lifecycle | SCRUM-21, SCRUM-89 | Issuing and previewing a QR leave balances unchanged. A valid confirmation creates one redemption and one negative ledger entry. An expired, unknown, wrong-café, or previously used code produces no new deduction. |
    | T09 · Redemption races | SCRUM-21 | Two simultaneous confirmations of the same QR commit at most once. Two different codes against a balance that covers only one reward can spend it only once. A paused or repriced reward, or a balance that dropped after QR issuance, fails confirmation. |
    | T10 · Dashboard reconciliation | SCRUM-22 | Empty metrics are zero. Seeded totals match underlying records, subsequent purchase and redemption increments match expectations, and redemption leaves lifetime points issued unchanged. |
    | T11 · Migration and seed | SCRUM-88 | Clean setup and upgrade of representative data succeed. Running the seed twice keeps fixture totals stable. A second device can sign in and use the review build. |
    | T12 · End-to-end review | All workflows | A second teammate runs the demonstration below. Customer, cashier, and owner see consistent results from the shared environment. |

    ### Demo script

    1. Start with the customer at **0 points in Café A** and **10 points in Café B**. Use the seeded Café A rule of 1 point per dollar with floor rounding and a reward costing 20 points.
    2. Show the café cards, select Café A, and open the member QR. Scan it on the cashier device and record a **$24.75** purchase using a fresh receipt. Confirm **24 points** and a single purchase entry. Submit the same receipt again and show that the balance remains **24**.
    3. Request the Café A reward QR. Show that the balance remains **24** before staff confirmation. Preview and confirm on the cashier device. Refresh the customer's balance and history and show **4 points**.
    4. Scan or confirm the used QR again. Show the “already used” state and verify that Café A remains at **4** and Café B remains at **10**.
    5. Open the Café A owner dashboard. Relative to the seeded baseline, purchase count is up **1**, points issued are up **24**, and confirmed redemptions are up **1**. Demonstrate reward pause/resume if time permits.

    ### Sprint 2 Definition of Done

    - Each story and task meets its Jira acceptance criteria. Code is reviewed and merged, and migrations and setup instructions work for a teammate.
    - The customer, cashier, and owner flows run against the shared review environment with consistent balances and dashboard totals.
    - Duplicate receipt, duplicate reward QR, insufficient funds, and café isolation checks pass. Test results and any open defects are recorded in Jira.
    - The team can reset the demo data and complete the scripted review on the intended devices. Remaining release validation and presentation follow-ups are tracked in Sprint 3.
