import SwiftUI
import StrandDesign
import WhoopProtocol

struct WhatsNewView: View {
    enum Presentation {
        case bump
        case bell
    }

    let presentation: Presentation
    let onClose: () -> Void

    var onFind: ((NoopRoute) -> Void)? = nil

    init(presentation: Presentation = .bump, onClose: @escaping () -> Void, onFind: ((NoopRoute) -> Void)? = nil) {
        self.presentation = presentation
        self.onClose = onClose
        self.onFind = onFind
    }

    private struct Highlight {
        let icon: ReleaseReadingIcon
        let title: String
        let detail: String

        var star = false
        #if os(iOS)
        var symbol = ""
        var tint: UInt32 = 0
        var find: NoopRoute? = nil
        #endif
    }

    private static let highlights: [Highlight] = [
        Highlight(icon: .sync, title: "Weather on Today", detail: "The sky behind your rings follows the weather.", star: true, symbol: "cloud.sun.fill", tint: 0x8FD4F7, find: .settingsLook),
        Highlight(icon: .sync, title: "Beat jet lag", detail: "A plan that moves your body clock to the time there.", star: true, symbol: "airplane", tint: 0xFFB27A),
        Highlight(icon: .fitness, title: "Fasting", detail: "Pick a plan, watch it on your Lock Screen, earn your perfect week.", symbol: "timer", tint: 0xB3A8FF, find: .nutrition),
        Highlight(icon: .fitness, title: "Your real calorie burn", detail: "Maintenance learns from what you eat and weigh.", symbol: "scalemass.fill", tint: 0xF2B45C, find: .nutrition),
        Highlight(icon: .chest, title: "Your day, sorted", detail: "One card at a time. Swipe it away and it's handled.", symbol: "rectangle.stack.fill", tint: 0xFFC26B, find: .today),
        Highlight(icon: .chest, title: "Off the record", detail: "Ghost chats with Svea vanish when you're done.", symbol: "bubble.left.and.bubble.right.fill", tint: 0x9B8BD6, find: .settingsSvea),
        Highlight(icon: .fitness, title: "Train in rounds", detail: "Tabata and interval timers, and race your fastest run.", symbol: "figure.run", tint: 0xFF8A5B, find: .fitness),
        Highlight(icon: .chest, title: "Skies", detail: "A new icon for the season.", symbol: "snowflake", tint: 0x6FD0FF, find: .appIcon)
    ]

    static let patchNotes: [(version: String, groups: [(title: String, lines: [String])])] = [
        ("12.2.3", [
            ("Today", [
                "The sky behind your rings follows the weather where you are: sun, rain, snow, stars and the moon. Pick your city on the card that asks, or in Settings › Look and feel.",
                "Today's cards sit in one stack. Swipe one away, with Undo; when nothing waits, you're all set.",
                "Updates arrive as cards on Today, and the overview keeps them all.",
                "The donuts take new colours: strain warms up as it climbs, with its target marked.",
                "Clear glass cards, and pages grow out of the card you tap.",
                "Your Get younger plan checks in twice a day.",
            ]),
            ("Travel", [
                "Beat jet lag: Add › More › Jet lag. Search any city to see its sky and its time, and your plan tells you what to do now: light, sleep, coffee and meals, rebuilt from your nights every morning.",
            ]),
            ("Food and body", [
                "Fasting: plans from 12:12 to 20:4, a Today card, a timer on your Lock Screen and in the Dynamic Island, and a buzz when you reach your goal.",
                "Your fasts shows your week, your best and your streak, with badges to earn.",
                "Detox: cut out sugar, caffeine, alcohol or anything you name, and Aura counts your days clean.",
                "Maintenance learns your real calorie burn from what you eat and weigh, then gives you lose, keep and gain targets. Your calorie goal uses it.",
                "Meals other apps log in Apple Health come into your food log.",
            ]),
            ("Fitness", [
                "The timer runs work and rest rounds, Tabata included, and the strap buzzes as each round starts.",
                "On a saved route, race your fastest earlier run: the card shows how far ahead or behind you are.",
                "Routes are coloured by heart-rate zone.",
                "Weights follow your unit setting everywhere.",
                "Steps leave out swims, rides and rows.",
                "Imported sessions can be removed, and they stay gone.",
            ]),
            ("Health and sleep", [
                "Data › Doctor report makes a one-page PDF of 30 or 90 days.",
                "Fitbit's SpO2 and breathing fill the nights your strap missed.",
                "The alarm time you set is when your phone rings; the strap buzzes around it.",
                "Apple Health gets the right sport for each workout.",
            ]),
            ("Svea and Biscuit", [
                "Ghost chats vanish after 1, 6 or 24 hours, and Svea never remembers them.",
                "Svea writes notes on Nutrition, Water, Trends and every workout.",
                "Change with Svea on a routine opens a chat to say what to change.",
                "Biscuit glows as a living light, with new eye styles in Make it yours.",
            ]),
            ("Stacks", [
                "A Stacks widget: take a supplement from your Home Screen.",
                "A reminder 3 hours after you wake if your morning stack is still waiting.",
            ]),
            ("Your data", [
                "Backups now carry your routes, plans, stacks, habits, app icon and more.",
                "Restores show their progress.",
                "Storage, Backups and Your data are redesigned.",
            ]),
            ("Smoother", [
                "Today, sheets and pages redraw far less, so taps feel quicker.",
                "Lighter on battery during syncs.",
            ]),
            ("Skies", [
                "A new default icon for the season. Dusk and the others stay in Settings › Look and feel › App icon.",
            ]),
            ("Fixes", [
                "Aura opens with your data after the phone restarts.",
                "Calories follow a weight or height edit at once.",
                "Food photos work on newer AI models.",
                "Plus tons of other small fixes.",
            ]),
        ]),
        ("12.2.2", [
            ("Early 12.3.0", [
                "This update brings early pieces of 12.3.0. Fitbit support and the new Svea are still being built: try them and tell us what feels off.",
            ]),
            ("Svea", [
                "A new chat that feels like texting a friend. Swipe from the left for your chats, search, pin and archive. Svea titles each chat herself.",
                "Set a deeper model, and Fast or Think shows beside +.",
                "While she writes, the send button becomes Stop. Hold a reply to copy it, try again or share it.",
                "She answers in short bubbles, with a light tap as each one arrives. Tap the steps above a reply to see what she read.",
                "Settings › AI › How she talks: pick her personality and length, add your own instructions, and choose when she speaks first.",
                "She writes notes on Today, Sleep, Recovery, Stress, Fitness, Body age and every measure sheet. Tap a note to talk about it.",
                "Tell me at these moments sends her Today notes as notifications. It is off until you turn it on in Svea's settings.",
                "Every question carries a snapshot of your charts, so she answers faster.",
                "She remembers. Memory groups what she knows, Saved to memory has Undo, and she can refer back to earlier chats.",
                "Ask her for a routine (\"my knee hurts, make me something for today\") or a Get younger plan. She saves it only after your yes.",
                "What lines up with it: Aura finds which of your habits move your own numbers, on the phone. It shows on each measure sheet and in Trends › Compare signals.",
                "A new Body permission lets her see weight, body fat and VO2 max. It is off until you turn it on.",
            ]),
            ("Fitbit (early)", [
                "Setup asks what you wear: a strap, a Fitbit or nothing yet.",
                "Fitbit Air through Google Health brings nights with stages, heart rate, HRV, day totals and battery. Settings › Your data › Google Health guides you through your own Google link.",
                "Live heart rate comes from the Fitbit over Bluetooth while Aura is open.",
                "Settings › Your devices › Your Fitbit shows battery and firmware and has Buzz my Fitbit. Under Connections, Bluetooth and Google Health each have their own switch. With a strap, Bluetooth starts off to keep your phone cool.",
                "Aura's alarm buzzes the Fitbit when no strap holds the alarm.",
                "Fitbit days get Charge, scored against the Fitbit's own baseline.",
                "Settings › Your data › Sources picks which device each measure comes from. Charts mark where you switched devices.",
            ]),
            ("ECG on the WHOOP MG", [
                "Record an ECG on a 5.0 MG from Today › Heart. Aura measures every beat, compares the reading with an Apple Watch ECG and prints a PDF. We built it for the growing number of MG wearers, and it has not been tested on a strap yet. Please send us your feedback.",
            ]),
            ("Fitness", [
                "An exercise library of over 4,000 exercises with pictures and HD videos, offline. Search finds everyday names and typos.",
                "Import workouts from Strong and FitNotes.",
                "Add a backup in an exercise's menu. When the machine is taken, swap it in with one tap.",
                "Routines › + › Rotate routines. Fitness shows which routine is next.",
                "Settings › Fitness › Plates and bars loads the bar from the plates you own.",
                "Strength balance in Fitness › Strength shows the lift to bring up.",
                "Timed sets count down, and the strap buzzes when the time is up.",
                "The Lock Screen lift banner shows your sets and the rest bar, with Set done and Start set.",
                "Exercise notes, a reflection after each workout, and the next exercise comes up when the last rest ends.",
                "Tally sets go to Apple Health as strength workouts.",
                "Sexual activity is now an activity.",
            ]),
            ("Your ages and Labs", [
                "Your ages starts with a short setup (birthday, smoking, drinks) and a drag to reveal your body age.",
                "Body age now counts exercise, strength, nutrition, alcohol, smoking and your blood test. Each measure shows how sure Aura is, and body age updates weekly.",
                "A 20-year projection, and each group's change since last week.",
                "Blood age is worked out from nine blood markers.",
                "Labs reads a whole report from photos or a PDF. Out-of-range results come first, and you can edit, re-date or delete a report. The report's date reads larger.",
                "Out-of-range markers say what usually moves them.",
            ]),
            ("Bring your history in", [
                "A backup from another Noop app adds to your history and keeps what is already there. Importing it twice adds nothing.",
                "Every import gets a report and Undo. Your history shows a year of coverage by source.",
                "Open files and backups in Aura from Files or Mail.",
            ]),
            ("Today and sheets", [
                "Each measure has one sheet, the same from everywhere, with each device as a chip. Steps too: counted and estimated steps sit on one sheet.",
                "Today's one-off cards stack, and a chevron fans them out. A card you open leaves Today until tomorrow.",
                "A new Heart rate · Zones header: Today › Edit page.",
                "Log 17 common symptoms, such as headache, fatigue or sore throat.",
                "The timer banner has +1 min and Stop.",
            ]),
            ("Apple Health", [
                "Drinks go to Health as water. Scale weigh-ins carry BMI, body fat and lean mass.",
                "Indoor workouts are written as indoor.",
                "Aura writes only what changed, which is easier on battery.",
            ]),
            ("Fixes", [
                "Plus tons of other small fixes.",
            ]),
        ]),
        ("12.2.1", [
            ("Your ages and Get younger", [
                "Your ages is redesigned. As you scroll, the orb tucks into the header. A week stepper replays each week. Every factor shows where you are, your 6-month average and the years it adds or takes off.",
                "Drag the what-if slider on any factor to see your body age change.",
                "Get younger: pick Easy, Steady, Hard or your own age goal, and Aura builds the plan. Open Trends › Your ages › Get younger.",
                "Each week of the plan says what to aim for and which habit to add.",
                "Your plan sits on Today, under the orb or rings. It shows this week's aim and habit for each target, and what moved since yesterday.",
                "Pace of aging shows how many days your body ages per year, over the last 12 weeks.",
                "Body age can count your waist or your scale's body fat: Settings › Trends and scores › Body shape in body age.",
                "Resting heart rate is now judged against people of your age and sex.",
                "Body age targets show in Goals, and a Sunday notice tells you how your body age moved.",
                "Trends shows body age with one decimal and this week's change. Each marker shows the years it adds or takes off.",
            ]),
            ("Tally", [
                "Count the reps you do between everything. Type \"30 push-ups 20 squats\" in +, or tap a Tally tile to add your usual set.",
                "Nine moves, each with its own 3D picture. To choose your three, hold a Tally tile and pick Edit.",
                "Fitness › Tally shows lifetime counts, your streak or record, and a page for each move with every day, your usual hours, bests and milestones.",
                "Reps from Lift workouts count too, and Tally sets feed muscle freshness.",
            ]),
            ("Stress", [
                "One stress page for every way in, with a week you can swipe through and a reason for every gap.",
                "Trends for the whole day, awake and asleep, from 30 days to a year.",
                "One Low / Medium / High scale everywhere.",
                "An optional Stress card for Today: Edit page › Stress.",
            ]),
            ("Today", [
                "Pull down on Today to sync, with dial clicks as you pull.",
                "Stacks: your supplements stand as capsules on a shelf. Tap one to take it.",
                "A new Timer card with round presets and a dial for any length.",
                "The alarm card counts down to your alarm and says when to be asleep.",
                "A big heart rate card: Edit page › Heart rate · Big.",
                "Pull the timeline down to see your week as habit lanes.",
                "Cards like activity checks now sit under the orb or rings.",
            ]),
            ("Trends", [
                "Your week: body age, this week against last, your plan and your nights, ready to share.",
                "Compare signals puts two signals on one chart, gives a plain answer, and adds What moves your numbers.",
                "Every marker and score trend has its own colour and is drawn on your normal band.",
                "Capacity is now Cardio fitness, in Your ages.",
            ]),
            ("Look and settings", [
                "Choose your fourth tab: Nutrition, Water or Sleep. Settings › Look and feel › Fourth tab.",
                "Turn food tracking off and keep water: Settings › Look and feel › Food tracking.",
                "Settings in colour, with a tile on every row.",
                "Sheets take the colour of what they show.",
                "Live heart-rate banner in three styles, Pulse, Ring or Minimal: Settings › Strap.",
                "Charts read on a sideways drag. Up and down scrolls the page.",
                "New colour designs for Experiments, Last night, sleep edit, soreness and the nutrition goal.",
                "Score pages end with an About section.",
                "Your own journal items can use any of the 388 photoreal pictures.",
                "Back swipes feel like iOS's own.",
            ]),
            ("Strap and data", [
                "If a 5.0/MG strap holds its history back, Aura says so instead of showing \"Syncing\" forever.",
                "A removed and re-added strap keeps its nights.",
                "Buzz strap on a 5.0/MG no longer clears your wake alarm.",
                "A restored 5.0/MG shows the right battery estimate.",
                "Sync gets its own Live Activity again.",
                "Weigh-ins made in Aura reach Apple Health at their own time.",
                "A drink logged as food counts toward water.",
                "Imports read Apple Health exports in other languages, and FIT files for skiing, snowboarding and rowing.",
                "Safer backups, and power saving now also slows syncs started by the strap.",
            ]),
            ("Fixes", [
                "Holding a card to edit the page no longer opens it.",
                "Dragging over Your day scrolls the page again.",
                "The water card updates when the day turns over.",
                "An edited night is drawn from its edited bedtime.",
                "A stopped experiment shows its result right away.",
                "The cycle tile no longer stays on \"learning\".",
                "Stress and widgets follow Day ends at.",
                "Faster tab switching and faster Fitness visits.",
            ]),
        ]),
        ("12.2.0", [
            ("Food", [
                "Nutrition has its own tab: everything you eat and drink, against what you burn.",
                "Find a food by name or barcode, or scan the label. Typed meals like \"2 eggs and toast\" split into foods on your phone.",
                "Show Svea a photo or describe a meal, and it estimates every food and its ingredients. Turn on Settings › AI companion with your own AI key, then use the camera in Log food.",
                "Over 400 photoreal food pictures. Pick one for your own foods too.",
                "Recipes: add ingredients from one search, set the total weight and the servings.",
                "Aura learns your usual meals by time of day. Say \"Log a meal in Aura\", then \"the usual\".",
                "A food quality score, the day's full label, and a week view.",
                "Food on Today, on Home and Lock Screen widgets, and in Share.",
                "Your calorie goal follows the day's training.",
                "Food and your nights: see how eating habits match the sleep, HRV and recovery after.",
            ]),
            ("Water", [
                "The water screen is your day: a glass, a pace dial and your usual drinks. Hold the glass and drag to pick any drink.",
                "Your goal comes from your body, and hot days raise it.",
                "Reminders when you fall a glass behind, and a water Live Activity.",
                "Log a glass in one tap from a widget, Control Center or Siri.",
                "Water streaks, perfect days and a water quest.",
            ]),
            ("Weight and plans", [
                "Set a goal weight and a pace. A forecast shows when you get there.",
                "Choose a way of eating or a fasting window, take diet breaks, and check in weekly.",
                "One weight and one body fat everywhere, each reading named by its source.",
            ]),
            ("Today and Lock Screen", [
                "Settings sits behind the gear on Today.",
                "A new header look, Rings · Glance.",
                "A timer that buzzes your strap at the end. Hold a section on Today and add Timer.",
                "Recovery, Sleep score, HRV, resting heart rate, Stress level, strain and strap battery on the Lock Screen. Hold the Lock Screen, tap Customize and add Aura's widgets.",
                "One Live Activity that shows what matters right now.",
                "Your day can end at sleep or at midnight: Settings › Look and feel › Day ends at.",
            ]),
            ("Sleep", [
                "A morning sheet asks how you slept, with last night's late meal or alcohol already filled in.",
                "Experiments: test one change on your sleep and get a verdict. Open Trends › Experiments and log each night from Today.",
                "Sleep need is learned night by night, and every night is scored on its own regularity.",
                "Naps from 10 minutes.",
            ]),
            ("Fitness", [
                "Easy walks and runs are found from your steps.",
                "Start Weightlifting without a routine.",
                "Planned routines show in your week.",
                "Import your OpenGym history and plans.",
                "Choose where your steps come from: Settings › Data › Sources › Steps from.",
            ]),
            ("Pages and look", [
                "Score pages show Trends cards with your usual range.",
                "Sheets take their page's colour and get taller charts.",
                "Cards grow into the pages they open, and Back shrinks them home.",
                "A glass tab bar.",
                "Settings in one place, in Apple's own look.",
                "Your strap page shows firmware and time on the wrist.",
                "A Mono app icon: Settings › Look and feel › App icon.",
            ]),
            ("Languages", [
                "Aura in Georgian, German and Russian.",
            ]),
            ("Fixes", [
                "Hevy history sync no longer stops on an error.",
                "Apple Health asks only for what Aura reads and writes. To tidy up, open the Health app, tap your picture, then Apps › Aura, and turn off what you don't need.",
                "Faster pages and smoother backgrounds.",
            ]),
        ]),
    ]

    static let testerChecks: [String] = [
    ]

    static func showsIcons(_ version: String) -> Bool {
        let n = version.split(separator: ".").compactMap { Int($0) }
        return !isPatch(version) || n.lexicographicallyPrecedes([12, 2, 3]) == false
    }

    static func isPatch(_ version: String) -> Bool {
        let parts = version.split(separator: ".")
        return parts.count > 2 && parts[2] != "0"
    }

    private var currentRelease: AppChangelog.Release? { AppChangelog.releases.first }

    var body: some View {
        NoopWhatsNewPage(eyebrow: presentation == .bell ? "Version notes" : "New",
                         version: Self.shortVersion(AppChangelog.currentVersion),
                         buttonTitle: presentation == .bell ? "Done" : "Continue",

                         features: Self.highlights.map {
                             NoopWhatsNewPage.Feature(symbol: $0.symbol, tint: $0.tint, title: $0.title, detail: $0.detail,
                                                      star: $0.star, find: onFind == nil ? nil : $0.find)
                         },
                         onClose: onClose, onFind: onFind,
                         patches: Self.patchNotes,
                         checks: Self.testerChecks) { NoopAuraVersions() }
    }

    private var sheetBody: some View {
        VStack(spacing: 0) {

            Color.clear.frame(height: 46)

            VStack(spacing: 0) {
                Capsule()
                    .fill(Color.white.opacity(0.16))
                    .frame(width: 38, height: 4)
                    .padding(.top, 11)

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        releaseHeader
                        readings
                        releaseHistory
                    }
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    footer
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(NoopPalette.card)
            .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(0.55), radius: 24, y: -16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(NoopPalette.canvas.ignoresSafeArea())

        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .presentationBackground(.clear)
    }

    private var releaseHeader: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 9) {
                Text(presentation == .bell ? "Version notes" : "New")
                    .font(NoopSpecType.captionMicro)
                    .tracking(1.045)
                    .textCase(.uppercase)
                    .foregroundStyle(presentation == .bell ? NoopSpecTokens.textBody : NoopSpecTokens.auraPale)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        presentation == .bell
                            ? Color.white.opacity(0.07)
                            : NoopPalette.accent.opacity(0.14),
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )

                if let currentRelease {
                    Text(releaseStamp(currentRelease))
                        .font(NoopSpecType.subline)
                        .foregroundStyle(NoopPalette.textQuiet)
                }
            }

            VStack(alignment: .leading, spacing: 9) {
                Text(presentation == .bell ? "What \(Self.shortVersion(AppChangelog.currentVersion)) brought." : "New in Noop Aura.")
                    .font(.custom(NoopSpecType.Face.outfitLight, size: 27))
                    .tracking(-0.81)
                    .foregroundStyle(NoopPalette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                Text(
                    presentation == .bell
                        ? "What is new and where to find it, then every version before it."
                        : "The things worth a minute, each with a way straight to it. The rest is in the list below."
                )
                .font(NoopSpecType.body)
                .foregroundStyle(NoopPalette.textSecondary)
                .lineSpacing(NoopSpecType.lineSpacing(
                    size: 13.5,
                    cssLineHeight: 1.6,
                    face: NoopSpecType.Face.sansRegular
                ))
                .fixedSize(horizontal: false, vertical: true)
            }

            .offset(y: -2)
        }
        .padding(.horizontal, 22)
        .padding(.top, 18)
    }

    private var readings: some View {
        VStack(spacing: 0) {
            ForEach(Array(Self.highlights.enumerated()), id: \.offset) { index, highlight in
                releaseReading(highlight, first: index == 0)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 20)
    }

    static func shortVersion(_ version: String) -> String {
        let parts = version.split(separator: ".")
        return parts.count > 2 && parts[2] == "0" ? parts.prefix(2).joined(separator: ".") : version
    }

    private func releaseReading(_ highlight: Highlight, first: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 12) {
            releaseIcon(highlight.icon)
                .frame(width: 34, height: 34)
                .background(NoopPalette.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(NoopPalette.accent.opacity(0.18), lineWidth: 0.5)
                }

            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    Text(highlight.title)
                        .font(NoopSpecType.cardTitle)
                        .foregroundStyle(NoopPalette.textPrimary)
                    if highlight.star {
                        Image(systemName: "star.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(NoopPalette.accent)
                            .accessibilityLabel("Highlight")
                    }
                }
                Text(highlight.detail)
                    .font(.custom(NoopSpecType.Face.sansRegular, size: 12.5))
                    .foregroundStyle(NoopPalette.textSecondary)
                    .lineSpacing(NoopSpecType.lineSpacing(
                        size: 12.5,
                        cssLineHeight: 1.6,
                        face: NoopSpecType.Face.sansRegular
                    ))
                    .fixedSize(horizontal: false, vertical: true)
                #if os(iOS)
                if let route = highlight.find, let onFind {
                    Button { onFind(route) } label: {
                        HStack(spacing: 4) {
                            Text("Find it")
                            Image(systemName: "arrow.right").font(.system(size: 10, weight: .semibold))
                        }
                        .font(.custom(NoopSpecType.Face.sansSemiBold, size: 12.5))
                        .foregroundStyle(NoopPalette.accent)
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Find \(highlight.title)")
                }
                #endif
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        .padding(.top, 16)
        .padding(.bottom, 18)
        .overlay(alignment: .top) {
            if !first {
                Rectangle()
                    .fill(NoopSpecTokens.hairline)
                    .frame(height: 0.5)
            }
        }
    }

    private var releaseHistory: some View {
        LazyVStack(alignment: .leading, spacing: 11) {
            Text("Every version")
                .font(NoopSpecType.caption)
                .tracking(NoopSpecType.Tracking.caption)
                .textCase(.uppercase)
                .foregroundStyle(NoopPalette.textFaint)

            ForEach(Array(AppChangelog.releases.enumerated()), id: \.offset) { index, release in
                if beginsYear(index) {
                    Text(releaseYear(release.date) ?? release.date)
                        .font(NoopSpecType.caption)
                        .tracking(NoopSpecType.Tracking.caption)
                        .foregroundStyle(NoopPalette.textQuiet)
                        .padding(.top, index == 0 ? 0 : 8)
                }
                historyCard(release, installed: index == 0)
            }

            Text("The versions and their dates are real. The entries under each come from the release feed; none is invented for this screen.")
                .font(NoopSpecType.subline)
                .foregroundStyle(NoopPalette.textQuiet)
                .lineSpacing(NoopSpecType.lineSpacing(
                    size: 11.5,
                    cssLineHeight: 1.65,
                    face: NoopSpecType.Face.sansRegular
                ))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 22)
        .padding(.top, 24)
    }

    private func historyCard(_ release: AppChangelog.Release, installed: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Text(displayVersion(release.version))
                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(NoopSpecTokens.textBody)
                Text(release.date)
                    .font(NoopSpecType.subline)
                    .foregroundStyle(NoopPalette.textQuiet)
                if installed {
                    Text("installed")
                        .font(NoopSpecType.captionMicro)
                        .tracking(0.9)
                        .textCase(.uppercase)
                        .foregroundStyle(NoopSpecTokens.auraPale)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(NoopPalette.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                Spacer(minLength: 0)
            }

            Text(LocalizedStringKey(release.title))
                .font(NoopSpecType.rowLabelStrong)
                .foregroundStyle(NoopPalette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)

            ForEach(Array(release.items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top, spacing: 8) {
                    Circle()
                        .fill(NoopPalette.accent.opacity(0.72))
                        .frame(width: 4, height: 4)
                        .padding(.top, 7)
                    Text(LocalizedStringKey(item))
                        .font(NoopSpecType.subline)
                        .foregroundStyle(NoopPalette.textSecondary)
                        .lineSpacing(NoopSpecType.lineSpacing(
                            size: 11.5,
                            cssLineHeight: 1.55,
                            face: NoopSpecType.Face.sansRegular
                        ))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.028), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.white.opacity(0.055), lineWidth: 0.5)
        }
    }

    private var footer: some View {
        VStack(spacing: 6) {
            Button(action: onClose) {
                Text(presentation == .bell ? "Done" : "Start using it")
                    .font(.custom(NoopSpecType.Face.sansSemiBold, size: 15))
                    .foregroundStyle(NoopSpecTokens.onAura)
                    .frame(maxWidth: .infinity)
                    .frame(height: 58)
                    .background(NoopPalette.accent, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                    .shadow(color: NoopPalette.accent.opacity(0.28), radius: 13, y: 8)
            }
            .buttonStyle(.plain)

            Text(
                presentation == .bell
                    ? "Kept in Today's overview for as long as the version is installed."
                    : "Shown once. After this it lives in Today's overview, without the New on it."
            )
            .font(NoopSpecType.finePrint)
            .foregroundStyle(NoopPalette.textQuiet)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(minHeight: 17.6)
        }
        .padding(.horizontal, 22)
        .padding(.top, 18)
        .padding(.bottom, 26)
        .background {
            LinearGradient(
                stops: [
                    .init(color: NoopPalette.card.opacity(0), location: 0),
                    .init(color: NoopPalette.card, location: 0.38),
                    .init(color: NoopPalette.card, location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
        }
    }

    @ViewBuilder
    private func releaseIcon(_ icon: ReleaseReadingIcon) -> some View {
        NoopCanonicalGlyph(name: icon.canonicalName, size: 19, color: NoopPalette.accent)
    }

    private func beginsYear(_ index: Int) -> Bool {
        guard AppChangelog.releases.indices.contains(index) else { return false }
        guard index > 0 else { return true }
        return releaseYear(AppChangelog.releases[index].date)
            != releaseYear(AppChangelog.releases[index - 1].date)
    }

    private func releaseYear(_ date: String) -> String? {
        date.split(separator: " ")
            .map(String.init)
            .last(where: { token in
                token.count == 4 && token.allSatisfy(\.isNumber)
            })
    }

    private func displayVersion(_ raw: String) -> String {
        let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 3, parts.last == "0" else { return raw }
        return parts.dropLast().joined(separator: ".")
    }

    private func releaseStamp(_ release: AppChangelog.Release) -> String {
        let version = displayVersion(release.version)

        return version == "11.7" ? "11.7 · 17 September" : "\(version) · \(release.date)"
    }
}

private enum ReleaseReadingIcon {
    case companion, streak, chest, share, fitness, sync

    var canonicalName: NoopCanonicalGlyphName {
        switch self {
        case .companion: .spark
        case .streak: .check
        case .chest: .sparkSingle
        case .share: .share
        case .fitness: .run
        case .sync: .sync
        }
    }
}

#if os(iOS)

struct WhatsNewReleasePage: View {
    let release: AuraRelease
    let notes: AuraReleaseNotes
    let close: () -> Void

    var body: some View {

        let groups = notes.groups
        NoopWhatsNewPage(eyebrow: "Version notes",
                         version: WhatsNewView.shortVersion(release.version),
                         buttonTitle: "Done",
                         features: !WhatsNewView.showsIcons(release.version) ? [] : notes.highlights.map {
                             .init(symbol: $0.symbol, tint: UInt32($0.tint, radix: 16) ?? 0x4FB3F6, title: $0.title,
                                   detail: $0.detail, star: $0.star, find: nil)
                         },
                         onClose: close, onFind: nil,
                         footer: AnyView(NoopUpdateFooter(release: release, close: close)),
                         patches: groups.isEmpty ? [] : [(release.version, groups.map { ($0.title, $0.lines) })]) { NoopAuraVersions() }
    }
}

private struct NoopWhatsNewPage<History: View>: View {
    struct Feature {
        let symbol: String
        let tint: UInt32
        let title: String
        let detail: String
        let star: Bool
        let find: NoopRoute?
    }

    let eyebrow: String
    let version: String
    let buttonTitle: String
    let features: [Feature]
    let onClose: () -> Void
    let onFind: ((NoopRoute) -> Void)?

    var footer: AnyView? = nil

    var patches: [(version: String, groups: [(title: String, lines: [String])])] = []

    var checks: [String] = []
    @ViewBuilder let history: () -> History

    @State private var shown = false
    @State private var historyOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            NoopHTMLColor.canvas.ignoresSafeArea()
            RadialGradient(colors: [NoopHTMLColor.blue.opacity(shown ? 0.22 : 0), .clear],
                           center: .init(x: 0.5, y: 0.08), startRadius: 10, endRadius: 420)
                .ignoresSafeArea()
                .accessibilityHidden(true)

            ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: 0) {
                    hero
                    VStack(alignment: .leading, spacing: NoopSpace.l) {
                        ForEach(Array(features.enumerated()), id: \.offset) { i, feature in
                            row(feature).modifier(Rise(shown: shown, index: i, reduceMotion: reduceMotion))
                        }
                        ForEach(Array(patches.enumerated()), id: \.offset) { i, patch in
                            patchSection(patch.version, patch.groups, newest: i == 0)
                                .modifier(Rise(shown: shown, index: features.count + i, reduceMotion: reduceMotion))
                        }
                        if !checks.isEmpty {
                            checksBox.modifier(Rise(shown: shown, index: features.count + patches.count, reduceMotion: reduceMotion))
                                .id("checks")
                        }
                    }
                    .padding(.top, NoopSpace.xxl)
                    Button { historyOpen = true } label: {
                        Text("Every version")
                            .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                            .foregroundStyle(NoopHTMLColor.copy)
                            .frame(minHeight: 44)
                            .padding(.horizontal, NoopSpace.m)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, NoopSpace.l)
                }
                .padding(.horizontal, NoopSpace.l)
                .padding(.top, 44)
                .padding(.bottom, NoopSpace.l)
            }
            .scrollIndicators(.hidden)
            #if DEBUG

            .task {
                guard CommandLine.arguments.contains("--noop-notes-end") else { return }
                try? await Task.sleep(for: .seconds(1.5))
                reader.scrollTo("checks", anchor: .bottom)
            }
            #endif
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Group {
                    if let footer { footer } else { NoopActionButton(title: buttonTitle, action: onClose) }
                }
                    .padding(.horizontal, NoopSpace.l)
                    .padding(.top, NoopSpace.s)
                    .padding(.bottom, NoopSpace.s)
                    .background(NoopHTMLColor.canvas.ignoresSafeArea(edges: .bottom))
                    .environment(\.noopAccent, .of(NoopHTMLColor.blue))
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { noopWithAnimation(NoopMotion.reveal) { shown = true } }
        .sheet(isPresented: $historyOpen) {
            ScrollView { history().padding(.bottom, NoopSpace.xl) }
                .scrollIndicators(.hidden)
                .noopSheetHeader { NoopSheetHeader(title: "Every version") { historyOpen = false } }
                .background(NoopHTMLColor.canvas.ignoresSafeArea())
                .preferredColorScheme(.dark)
                .presentationDragIndicator(.visible)
        }
    }

    private var hero: some View {
        VStack(spacing: NoopSpace.s) {
            NoopAppIconArtwork(choice: .current)
                .frame(width: 84, height: 84)
                .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
                .shadow(color: NoopHTMLColor.blue.opacity(0.35), radius: 28, y: 10)
                .scaleEffect(shown || reduceMotion ? 1 : 0.9)
                .padding(.bottom, NoopSpace.xs)
                .accessibilityHidden(true)
            Text(eyebrow).textCase(.uppercase).tracking(1.4)
                .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .bold))
                .foregroundStyle(NoopHTMLColor.blueLight)
            Text("Aura \(version)")
                .font(NoopHTMLFont.outfit(NoopType.title1, weight: .regular)).tracking(-0.9)
                .foregroundStyle(NoopHTMLColor.ink)
                .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity)
        .opacity(shown ? 1 : 0)
    }

    private struct Rise: ViewModifier {
        let shown: Bool
        let index: Int
        let reduceMotion: Bool
        func body(content: Content) -> some View {
            content
                .opacity(shown ? 1 : 0)
                .offset(y: shown || reduceMotion ? 0 : 14)
                .animation(reduceMotion ? nil : NoopMotion.reveal.delay(0.12 + min(0.05 * Double(index), 0.3)), value: shown)
        }
    }

    private func patchSection(_ version: String, _ groups: [(title: String, lines: [String])], newest: Bool) -> some View {
        VStack(alignment: .leading, spacing: NoopSpace.xs) {
            Text(newest ? "In \(version)" : version)
                .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .bold))
                .tracking(0.8)
                .textCase(.uppercase)
                .foregroundStyle(newest ? NoopHTMLColor.blueLight : NoopHTMLColor.copy)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                if !group.title.isEmpty {
                    Text(group.title)
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .padding(.top, NoopSpace.s)
                        .accessibilityAddTraits(.isHeader)
                }
                VStack(alignment: .leading, spacing: NoopSpace.xs) {
                    ForEach(Array(group.lines.enumerated()), id: \.offset) { _, line in
                        bullet(line, mark: Circle().fill(newest ? NoopHTMLColor.blue : NoopHTMLColor.copy.opacity(0.6)).frame(width: 5, height: 5),
                               font: NoopHTMLFont.sans(newest ? NoopType.subhead : NoopType.footnote),
                               color: newest ? NoopHTMLColor.ink : NoopHTMLColor.copy)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var checksBox: some View {
        VStack(alignment: .leading, spacing: NoopSpace.xs) {
            Label("Testers: please check", systemImage: "flask.fill")
                .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .bold))
                .foregroundStyle(NoopHTMLColor.test)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(checks.enumerated()), id: \.offset) { _, line in
                bullet(line, mark: RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .strokeBorder(NoopHTMLColor.test, lineWidth: 1.2).frame(width: 9, height: 9),
                       font: NoopHTMLFont.sans(NoopType.footnote), color: NoopHTMLColor.ink)
            }
        }
        .padding(NoopSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NoopHTMLColor.test.opacity(0.08), in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous)
            .strokeBorder(NoopHTMLColor.test.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        .accessibilityElement(children: .combine)
    }

    private func bullet<Mark: View>(_ text: String, mark: Mark, font: Font, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: NoopSpace.s) {
            mark.alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                .accessibilityHidden(true)
            Text(text)
                .font(font)
                .foregroundStyle(color)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func row(_ f: Feature) -> some View {
        let content = HStack(alignment: .top, spacing: NoopSpace.m) {
            NoopIconTile(symbol: f.symbol, tint: Color(hex: f.tint), size: 46)
            VStack(alignment: .leading, spacing: 3) {

                Text(f.star ? "\(Text(f.title)) \(Text(Image(systemName: "star.fill")).font(.system(size: 10, weight: .semibold)).foregroundStyle(NoopHTMLColor.gold))" : "\(f.title)")
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                Text(f.detail)
                    .font(NoopHTMLFont.sans(NoopType.footnote))
                    .foregroundStyle(NoopHTMLColor.copy)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if f.find != nil { NoopChevron().padding(.top, 14) }
        }
        .contentShape(Rectangle())
        if let route = f.find, let onFind {
            Button { onFind(route) } label: { content }
                .buttonStyle(NoopHTMLPressStyle())
                .accessibilityHint("Opens it")
        } else {
            content
        }
    }
}
#endif
