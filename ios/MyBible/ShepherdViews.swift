// Shepherding's smaller pieces and its forms. Each person's page is in ShepherdPerson.swift. The tab's own screens are in ShepherdHome.swift;
// what is kept, and what counts as due, is in Shepherd.swift.

import SwiftUI
import PhotosUI
import ContactsUI
import UserNotifications

/// Pages that open over the tabs need the app's data and colours handed to them.
extension View { func carry(_ m: AppModel, _ p: Palette) -> some View { modifier(ClosesForWidgets(m: m)).environment(m).environment(\.palette, p).preferredColorScheme(p.dark ? .dark : .light) } }
extension String { func ifEmpty(_ s: String) -> String { isEmpty ? s : self } }

extension Date {
    var day: String { formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) }
    var when: String { formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()) }
}

// MARK: small pieces
struct Chip: View {
    @Environment(\.palette) private var p
    let name: String; let on: Bool; let go: () -> Void
    var body: some View {
        Button(action: go) {
            Text(name).font(.system(size: 12.5, weight: .medium)).padding(.horizontal, 12).padding(.vertical, 7).foregroundStyle(on ? p.accent : p.ink)
                .pane(p, Capsule(), on: on)
        }.buttonStyle(.borderless).accessibilityAddTraits(on ? .isSelected : [])
    }
}
struct Avatar: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    let x: Person; var size: CGFloat = 42
    static func color(_ x: Person, _ p: Palette) -> Color {
        x.isMe ? p.accent : Color(hue: Double(x.id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xffff } % 360) / 360, saturation: 0.42, brightness: 0.62)
    }
    var body: some View {
        Group {
            if let i = m.photo(x.id) { Image(uiImage: i).resizable().scaledToFill().frame(width: size, height: size, alignment: .top) }
            else {
                Self.color(x, p)
                    .overlay { if x.isMe || x.initials.isEmpty { Image(systemName: "person.fill").font(.system(size: size * 0.42)) } else { Text(x.initials).font(.system(size: size * 0.36, weight: .semibold)) } }.foregroundStyle(.white)
            }
        }.frame(width: size, height: size).clipShape(Circle()).accessibilityHidden(true)
    }
}

extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }

// MARK: forms
struct LogForm: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State var l: LogItem
    @State private var again = false
    @State private var sure = false
    @State private var day = Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()
    var body: some View {
        let who = m.flock.person(l.pid), me = who?.isMe ?? false, visit = LogKind.of(l.kind).visit, old = m.shep["s-l-" + l.id] != nil, kind0: String = { if case .log(let x)? = m.shep["s-l-" + l.id] { return x.kind }; return "" }(), box = RoundedRectangle(cornerRadius: 26, style: .continuous)
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if let who { VStack(spacing: 8) { Avatar(x: who, size: 72); Text(me ? "My walk" : who.name).font(.system(size: 22, weight: .semibold)).foregroundStyle(p.ink) } }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(LogKind.list(me: me) + (["missed", "excused"].contains(kind0) ? [LogKind.of("missed"), LogKind.of("excused")] : kind0.hasPrefix("pass") ? [LogKind.of(kind0)] : []), id: \.id) { k in
                            let on = l.kind == k.id, c = k.color(p)
                            Button { withAnimation(.snappy(duration: 0.2)) { l.kind = k.id } } label: {
                                VStack(spacing: 7) { Image(systemName: k.icon).font(.system(size: 19, weight: .medium)).frame(height: 23).foregroundStyle(on ? (p.dark ? .black : .white) : c); Text(k.id == "church" ? "Church" : k.id == "missed" ? "Absent" : k.id == "excused" ? "Good reason" : k.name).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.75).foregroundStyle(on ? (p.dark ? .black : .white) : p.ink) }
                                    .padding(.horizontal, 4).frame(maxWidth: .infinity).frame(height: 74).background { if on { RoundedRectangle(cornerRadius: 22, style: .continuous).fill(c) } }.pane(p, RoundedRectangle(cornerRadius: 22, style: .continuous)).contentShape(Rectangle())
                            }.buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    TextField(me ? "What happened? What did God say?" : "How did it go?", text: $l.text, axis: .vertical).font(.system(size: 17)).lineLimit(4...12).padding(18).pane(p, box)
                    VStack(spacing: 12) {
                        DatePicker("When", selection: Binding(get: { Date(ms: l.at) }, set: { l.at = $0.ms }), in: ...Date(), displayedComponents: Attend(rawValue: l.kind) != nil ? .date : [.date, .hourAndMinute])
                        if !me && who != nil {
                            Divider()
                            Toggle(visit ? "Plan the next visit" : "Pick the next day to follow up", isOn: $again.animation(.snappy))
                            if again { DatePicker("Day", selection: $day, in: Date()..., displayedComponents: visit ? [.date, .hourAndMinute] : .date) }
                        }
                    }.font(.system(size: 16)).foregroundStyle(p.ink).padding(.horizontal, 18).padding(.vertical, 14).pane(p, box)
                    Button { save() } label: { Text("Save").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 54).background(Capsule().fill(p.accent)) }.buttonStyle(Press())
                    if old { Button("Delete", role: .destructive) { sure = true }.font(.system(size: 16)).foregroundStyle(p.red) }
                }.padding(.horizontal, 16).padding(.bottom, 30).frame(maxWidth: 560).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively).background(GlassBack())
            .navigationTitle("").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .confirmationDialog("Delete this from the history?", isPresented: $sure, titleVisibility: .visible) { Button("Delete", role: .destructive) { m.removeDoc("s-l-" + l.id); dismiss() } }
        }.tint(p.accent)
    }
    private func save() {
        let visit = LogKind.of(l.kind).visit
        l.text = l.text.trimmingCharacters(in: .whitespacesAndNewlines)
        m.save(l)
        if again, var x = m.flock.person(l.pid), !x.isMe { if visit { x.visitOn = day.ms } else { x.next = day.ms }; m.save(x) }
        dismiss()
    }
}

/// Pick a day for one visit or follow-up. After it is ticked, the usual frequency takes over again.
struct PlanDay: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let x: Person, duty: Duty
    @State private var day = Date()
    @State private var rep = 0
    var body: some View {
        let plan = x.plan(duty), set = plan.map { _ in 1.0 } ?? (duty == .visit ? x.visitOn : duty == .reach ? x.next : 0)
        NavigationStack {
            Form {
                if duty != .reach {
                    Section {
                        DatePicker(rep == 0 ? "When" : "Starting", selection: $day, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: [.date, .hourAndMinute])
                        Picker("Repeat", selection: $rep) {
                            if duty == .visit { Text("Just once").tag(0) }
                            ForEach(Repeat.choices, id: \.self) { Text(Every.name($0)).tag($0) }
                        }
                    } footer: { Text(rep == 0 ? "This day comes first. Once you tick it off, it goes back to how often you set." : Repeat(at: day.ms, every: rep).words + ". You get a reminder " + (duty == .visit ? "an hour before" : "at that time") + ", and ticking it off moves it on to the next one.") }.listRowBackground(p.pane)
                } else {
                Section { DatePicker("When", selection: $day, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date) } footer: { Text("This day comes first. Once you tick it off, it goes back to how often you’ve set.") }.listRowBackground(p.pane)
                }
                if set > 0 { Section { Button("Take this day off", role: .destructive) { keep(0) } }.listRowBackground(p.pane) }
            }
            .scrollContentBackground(.hidden).background(GlassBack())
            .navigationTitle("\(duty.name) \(x.first)").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("Save") { keep(day.ms) } } }
            .onAppear {
                let c = Calendar.current, soon = c.date(bySettingHour: duty == .pray ? 7 : 18, minute: 0, second: 0, of: Date().addingTimeInterval(86400)) ?? Date()
                if let plan { rep = plan.every; day = plan.next(c.startOfDay(for: Date())) ?? soon } else { rep = duty == .pray ? 7 : 0; day = duty == .reach ? (x.next > Date().ms ? Date(ms: x.next) : soon) : duty == .visit && x.visitOn > Date().ms ? Date(ms: x.visitOn) : soon }
            }
        }.tint(p.accent)
    }
    private func keep(_ d: Double) {
        if var y = m.flock.person(x.id) {
            let r = d > 0 ? rep : 0
            switch duty {
            case .reach: y.next = d
            case .visit: y.visitOn = r == 0 ? d : 0; y.visitAt = r == 0 ? 0 : d; y.visitRep = r
            case .pray: y.prayAt = r == 0 ? 0 : d; y.prayRep = r
            }
            if d > 0, !y.isMe, !duty.on(y) { y.care.insert(duty == .pray ? "pray" : "follow") }
            m.save(y)
        }
        dismiss()
    }
}

enum Every {
    static func name(_ n: Int) -> String { switch n { case 0: "When I choose"; case 1: "Every day"; case 2: "Every 2 days"; case 7: "Every week"; case 14: "Every 2 weeks"; case 30: "Every month"; case 60: "Every 2 months"; case 90: "Every 3 months"; case 180: "Every 6 months"; case 365: "Every year"; default: "Every \(n) days" } }
}

struct PersonForm: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State var x: Person
    let isNew: Bool
    @State private var request = ""
    @State private var sure = false
    @State private var picked: PhotosPickerItem? = nil
    @State private var photo: UIImage? = nil       // a new photo, kept when you save
    @State private var noPhoto = false
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 10) {
                        Group { if let photo { Image(uiImage: photo).resizable().scaledToFill().frame(width: 92, height: 92, alignment: .top).clipShape(Circle()) } else if noPhoto { Circle().fill(p.ink.opacity(0.1)).frame(width: 92, height: 92).overlay { Image(systemName: "person.fill").font(.system(size: 36)).foregroundStyle(p.faint) } } else { Avatar(x: x, size: 92) } }
                        HStack(spacing: 18) {
                            PhotosPicker(photo != nil || (!noPhoto && m.photo(x.id) != nil) ? "Change photo" : "Add photo", selection: $picked, matching: .images)
                            if photo != nil || (!noPhoto && m.photo(x.id) != nil) { Button("Remove", role: .destructive) { photo = nil; noPhoto = true } }
                        }.font(.system(size: 14, weight: .medium)).buttonStyle(.borderless)
                    }.frame(maxWidth: .infinity)
                }.listRowBackground(Color.clear)
                if !x.isMe {
                    Section {
                        TextField("Name", text: $x.name).textContentType(.name).textInputAutocapitalization(.words)
                        TextField("Phone", text: $x.phone).keyboardType(.phonePad).textContentType(.telephoneNumber)
                        TextField("Email", text: $x.email).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                        TextField("Address", text: $x.address, axis: .vertical).textContentType(.fullStreetAddress)
                        Button { ContactPicker.shared.pick(fill) } label: { Label("Fill in from Contacts", systemImage: "person.crop.circle") }
                    }.listRowBackground(p.pane)
                    Section("I’m") {
                        ForEach(Care.all, id: \.id) { c in
                            Toggle(isOn: Binding(get: { x.care.contains(c.id) }, set: { if $0 { x.care.insert(c.id) } else { x.care.remove(c.id) } })) { Label(c.id == "pray" ? "Praying for them" : c.id == "follow" ? "Following them up" : "Helping them grow in Christ", systemImage: c.icon) }
                        }
                    }.listRowBackground(p.pane)
                    Section {
                        ForEach(Duty.allCases.filter { $0.on(x) }) { every($0) }
                        Toggle("Follow up on a day I choose", isOn: Binding(get: { x.next > 0 }, set: { x.next = $0 ? (Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()).ms : 0 }).animation())
                        if x.next > 0 { DatePicker("Day", selection: Binding(get: { Date(ms: x.next) }, set: { x.next = $0.ms }), displayedComponents: .date) }
                    } header: { Text("How often") } footer: { Text("When you tick one off, it comes back after this long.") }.listRowBackground(p.pane)
                    Section("About them") {
                        Toggle("Birthday", isOn: Binding(get: { !x.birthday.isEmpty }, set: { x.birthday = $0 ? "2000-01-01" : "" }).animation())
                        if let d = Birthday.date(x.birthday) { DatePicker("Born", selection: Binding(get: { d }, set: { x.birthday = Birthday.make($0) }), in: ...Date(), displayedComponents: .date) }
                        TextField("Group or ministry", text: $x.group)
                        TextField("Work or school", text: $x.work)
                        TextField("Family", text: $x.family, axis: .vertical)
                        TextField("How we met", text: $x.met, axis: .vertical)
                    }.listRowBackground(p.pane)
                }
                Section(x.isMe ? "What I’m working on" : "Notes") { TextField(x.isMe ? "Where I want to grow" : "Where they are with God, what they need", text: $x.about, axis: .vertical).lineLimit(3...10) }.listRowBackground(p.pane)
                if isNew { Section("First prayer request") { TextField("What to pray for (optional)", text: $request, axis: .vertical) }.listRowBackground(p.pane) }
                if !isNew && !x.isMe {
                    Section {
                        Button(x.away ? "Bring back to my list" : "Put away") { x.away.toggle(); keep() }
                        Button("Delete", role: .destructive) { sure = true }
                    } footer: { Text("Put away takes them off your lists but keeps everything.") }.listRowBackground(p.pane)
                }
            }
            .scrollContentBackground(.hidden).background(GlassBack())
            .navigationTitle(isNew ? "Add someone" : x.isMe ? "My own walk" : "Edit").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { keep() }.disabled(x.name.trimmingCharacters(in: .whitespaces).isEmpty && !x.isMe) }
            }
            .onChange(of: picked) { _, i in guard let i else { return }; Task { @MainActor in if let d = try? await i.loadTransferable(type: Data.self), let u = UIImage(data: d) { photo = AppModel.portrait(u); noPhoto = false } } }
            .confirmationDialog("Delete \(x.name), with their prayer requests and history? This can’t be undone.", isPresented: $sure, titleVisibility: .visible) { Button("Delete", role: .destructive) { m.removePerson(x.id); dismiss() } }
        }.tint(p.accent)
    }
    private func every(_ d: Duty) -> some View {
        Picker(d.name, selection: Binding(get: { x.own.contains(d.rawValue) ? x[keyPath: d.key] : -1 }, set: { if $0 < 0 { x.own.remove(d.rawValue) } else { x[keyPath: d.key] = $0; x.own.insert(d.rawValue) } })) {
            Text("Same as everyone (\(Every.name(m.flock.me.defs[d.at]).lowercased()))").tag(-1)
            ForEach(d.choices, id: \.self) { Text(Every.name($0)).tag($0) }
        }
    }
    private func fill(_ c: CNContact) {
        func has(_ k: String) -> Bool { c.isKeyAvailable(k) }
        let name = [c.givenName, c.familyName].filter { !$0.isEmpty }.joined(separator: " ").ifEmpty(has(CNContactOrganizationNameKey) ? c.organizationName : "")
        if !name.isEmpty { x.name = name }
        if has(CNContactPhoneNumbersKey), let n = c.phoneNumbers.first(where: { [CNLabelPhoneNumberMobile, CNLabelPhoneNumberiPhone].contains($0.label ?? "") }) ?? c.phoneNumbers.first { x.phone = n.value.stringValue }
        if has(CNContactEmailAddressesKey), let e = c.emailAddresses.first { x.email = e.value as String }
        if has(CNContactPostalAddressesKey), let a = c.postalAddresses.first { x.address = CNPostalAddressFormatter.string(from: a.value, style: .mailingAddress) }
        if has(CNContactBirthdayKey), let b = c.birthday, let mo = b.month, let d = b.day { x.birthday = String(format: "%04d-%02d-%02d", b.year ?? 0, mo, d) }
        if let d = (has(CNContactImageDataKey) ? c.imageData : nil) ?? (has(CNContactThumbnailImageDataKey) ? c.thumbnailImageData : nil), let u = UIImage(data: d) { photo = AppModel.portrait(u); noPhoto = false }
    }
    private func keep() {
        x.name = x.name.trimmingCharacters(in: .whitespaces)
        // steps ticked on the page behind stay
        if let cur = m.flock.person(x.id), !isNew { x.steps = cur.steps }
        m.save(x)
        if let photo { m.setPhoto(x.id, photo) } else if noPhoto { m.setPhoto(x.id, nil) }
        let r = request.trimmingCharacters(in: .whitespacesAndNewlines)
        if !r.isEmpty { m.save(PrayerRequest(pid: x.id, text: r)) }
        dismiss()
    }
}

/// Apple's own contact chooser: the app only sees the one person you pick.
final class ContactPicker: NSObject, CNContactPickerDelegate {
    static let shared = ContactPicker()
    private var done: ((CNContact) -> Void)?
    func pick(_ done: @escaping (CNContact) -> Void) {
        self.done = done
        let v = CNContactPickerViewController(); v.delegate = self
        var top = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
        while let n = top?.presentedViewController { top = n }
        top?.present(v, animated: true)
    }
    func contactPicker(_ v: CNContactPickerViewController, didSelect c: CNContact) { done?(c); done = nil }
}

/// How often to follow up, visit and pray, for everyone at once.
struct RhythmSheet: View {
    @Environment(AppModel.self) private var m
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            let f = m.flock, own = f.people.filter { !$0.own.isEmpty }
            Form {
                Section {
                    ForEach(Duty.allCases) { d in
                        Picker(selection: Binding(get: { f.me.defs[d.at] }, set: { var x = m.flock.me; x.defs[d.at] = $0; m.save(x) })) { ForEach(d.choices, id: \.self) { Text(Every.name($0)).tag($0) } } label: { Label(d.name, systemImage: d.icon) }
                    }
                } header: { Text("Everyone") } footer: { Text("Tick someone off and they come back after this long. To give one person their own, tap how often on their page.") }.listRowBackground(p.pane)
                if !own.isEmpty {
                    Section {
                        ForEach(own) { x in HStack(spacing: 12) { Avatar(x: x, size: 34); VStack(alignment: .leading, spacing: 2) { Text(x.name).foregroundStyle(p.ink); Text(Duty.allCases.filter { x.own.contains($0.rawValue) }.map { "\($0.name) \(Every.name(f.often(x, $0)).lowercased())" }.joined(separator: " · ")).font(.system(size: 12.5)).foregroundStyle(p.muted) }; Spacer(minLength: 0); Button("Reset") { withAnimation { var y = x; y.own = []; m.save(y) } }.font(.system(size: 14, weight: .medium)).buttonStyle(.borderless) } }
                    } header: { Text("With their own") }.listRowBackground(p.pane)
                }
            }
            .scrollContentBackground(.hidden).background(GlassBack())
            .navigationTitle("How often").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.tint(p.accent)
    }
}
