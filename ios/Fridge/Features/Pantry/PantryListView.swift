import SwiftUI

/// F1.4: the home screen. Tabs (All / Fridge / Freezer / Pantry) with counts, expiry badges,
/// "Use these first", search, grouped batches ("Milk ×2"), swipe left for Used / Discard with undo.
struct PantryListView: View {
    let user: AppUser

    private enum Tab: Hashable {
        case all
        case location(StorageLocation)
    }

    @State private var items: [PantryItem] = []
    @State private var loaded = false
    @State private var loadError: String?
    @State private var tab: Tab = .all
    @State private var sort: PantrySort = .expiry
    @State private var search = ""
    @State private var expanded: Set<String> = []
    @State private var useFirstExpanded = true
    @State private var confirmDiscardExpired: [PantryItem]?
    /// Select mode: tick items (or Select all per section), then Used / Thrown out (with Undo).
    @State private var selecting = false
    @State private var selected: Set<UUID> = []

    @State private var showAdd = false
    @State private var editing: PantryItem?
    @State private var showSettings = false
    @State private var showHistory = false
    @State private var showScan = false
    /// Empty pantry: both buttons' icon and text start at the same place (grows with text size).
    @ScaledMetric private var emptyLabelWidth: CGFloat = 170
    @State private var notice: String?
    @State private var pendingReview: ScanReview?
    @State private var resumingReview: ScanReview?
    @State private var undo: UndoAction?
    @State private var actionError: String?

    enum ClearScope: Equatable {
        case location(StorageLocation), staples, everything

        /// "the fridge", "your staples", "everything".
        var name: String {
            switch self {
            case .location(let l): "the \(l.title.lowercased())"
            case .staples: "your seasonings & staples"
            case .everything: "everything"
            }
        }

        func items(in all: [PantryItem]) -> [PantryItem] {
            switch self {
            case .location(let l): all.filter { $0.location == l && !$0.isStaple }
            case .staples: all.filter(\.isStaple)
            case .everything: all
            }
        }
    }

    private struct UndoAction: Equatable {
        let items: [PantryItem]
        let status: PantryItem.Status
        let id = UUID()
        var message: String {
            let what = items.count == 1 ? items[0].displayName : "\(items.count) items"
            return "\(what) \(status == .used ? "marked used" : "discarded")"
        }
    }

    var body: some View {
        NavigationStack {
            withSheets
                .sheet(item: $editing) { item in ItemFormView(mode: .edit(item)) { Task { await load() } } }
                .sheet(isPresented: $showSettings) { SettingsView(user: user) }
                .sheet(isPresented: $showHistory) { HistoryView { Task { await load() } } }
                .fullScreenCover(isPresented: $showScan) {
                    ScanView(onAddManually: { Task { try? await Task.sleep(for: .milliseconds(400)); showAdd = true } },
                             onSaved: { n in savedFromScan(n) })
                }
                .fullScreenCover(item: $resumingReview) { draft in
                    NavigationStack {
                        ScanReviewView(review: draft,
                                       onSaved: { n in resumingReview = nil; savedFromScan(n) },
                                       onDiscard: { resumingReview = nil },
                                       onRetake: nil,
                                       onAddManually: { resumingReview = nil; showAdd = true })
                    }
                }
                .alert("Finish reviewing your last scan?", isPresented: Binding(
                    get: { pendingReview != nil }, set: { if !$0 { pendingReview = nil } })) {
                    Button("Review") { resumingReview = pendingReview; pendingReview = nil }
                    Button("Discard", role: .destructive) { ScanReview.clearDraft(); pendingReview = nil }
                } message: {
                    Text("\(pendingReview?.rows.count ?? 0) items are waiting. Nothing has been added to your pantry yet.")
                }
                .task {
                    // A review left unfinished (e.g. the app was closed) can be resumed (F1.3).
                    if !showScan, let draft = ScanReview.loadDraft() { pendingReview = draft }
                }
                .overlay(alignment: .bottom) { undoToast }
                .safeAreaInset(edge: .bottom, spacing: 0) { selectionBar }
                .confirmationDialog(
                    "Discard \(confirmDiscardExpired?.count ?? 0) expired item\(confirmDiscardExpired?.count == 1 ? "" : "s")?",
                    isPresented: Binding(get: { confirmDiscardExpired != nil }, set: { if !$0 { confirmDiscardExpired = nil } }),
                    titleVisibility: .visible
                ) {
                    Button("Discard all", role: .destructive) {
                        if let list = confirmDiscardExpired { Task { await change(list, to: .discarded) } }
                        confirmDiscardExpired = nil
                    }
                } message: {
                    Text("They'll be marked as thrown out. You can undo right after.")
                }
                .alert("Something went wrong", isPresented: .constant(actionError != nil)) {
                    Button("OK") { actionError = nil }
                } message: { Text(actionError ?? "") }
        }
    }

    /// The list with its title, search and the add sheet (split out so the body type-checks quickly).
    private var withSheets: some View {
        content
            .navigationTitle("Pantry")
            .toolbar { toolbar }
            .searchable(text: $search, prompt: "Search your pantry")
            .refreshable { await load() }
            .task { await load() }
            // A tapped expiry reminder (F5.1): All, with Use these first open.
            .onChange(of: ExpiryReminders.shared.openPantryRequest) { _, _ in
                search = ""
                tab = .all
                useFirstExpanded = true
                Task { await load() }
            }
            .sheet(isPresented: $showAdd) {
                ItemFormView(mode: .add, via: items.isEmpty ? "empty_state" : "pantry") { Task { await load() } }
            }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if !loaded {
            ProgressView()
        } else if let loadError, items.isEmpty {
            ContentUnavailableView {
                Label("Couldn't load your pantry", systemImage: "exclamationmark.triangle")
            } description: { Text(loadError) } actions: {
                Button("Retry") { Task { await load() } }
            }
        } else if items.isEmpty {
            // Both ways to add, equally weighted (F1.4).
            ContentUnavailableView {
                Label("Your pantry is empty", systemImage: "refrigerator")
            } description: {
                Text("Add what's in your fridge, freezer and cupboards.")
            } actions: {
                // Stacked, full width: side by side, "Scan your fridge" was cut off.
                VStack(spacing: 12) {
                    Button { showScan = true } label: { emptyLabel("Scan your fridge", icon: "camera") }
                        .needsInternet()
                    Button { showAdd = true } label: { emptyLabel("Add manually", icon: "plus") }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.horizontal, 32)
            }
        } else {
            List {
                if !isSearching {
                    Section { tabPicker }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
                listSections
            }
            .listStyle(.insetGrouped)
            .animation(.default, value: items)
        }
    }

    private var isSearching: Bool { !search.trimmingCharacters(in: .whitespaces).isEmpty }

    private var tabPicker: some View {
        Picker("Location", selection: $tab) {
            Text("All \(items.count)").tag(Tab.all)
            ForEach(StorageLocation.allCases) { loc in
                Text("\(loc.title) \(items.filter { $0.location == loc && !$0.isStaple }.count)").tag(Tab.location(loc))
            }
        }
        .pickerStyle(.segmented)
    }

    @ViewBuilder
    private var listSections: some View {
        if isSearching {
            let found = PantryGrouping.searchResults(items, search: search, sort: sort)
            if found.isEmpty {
                Text("No items match \u{201C}\(search)\u{201D}").foregroundStyle(.secondary)
            } else {
                Section("Results") { rows(found, showLocation: true) }
            }
        } else {
            switch tab {
            case .all:
                let parts = PantryGrouping.sections(items)
                expiredSection(parts.expired)
                let groups = PantryGrouping.groups(parts.regular, sort: sort)
                let soon = groups.filter { $0.badge().isUseSoon }
                if !soon.isEmpty {
                    Section {
                        if useFirstExpanded || selecting { rows(soon, showLocation: true) }
                    } header: {
                        if selecting {
                            header("Use these first (\(soon.count))", items: soon.flatMap(\.items), color: .orange)
                        } else {
                            Button { withAnimation { useFirstExpanded.toggle() } } label: {
                                HStack {
                                    Text("Use these first (\(soon.count))")
                                    Spacer()
                                    Image(systemName: useFirstExpanded ? "chevron.down" : "chevron.right")
                                }
                            }
                            .foregroundStyle(.orange)
                        }
                    }
                }
                ForEach(StorageLocation.allCases) { loc in
                    let rest = groups.filter { $0.location == loc && !$0.badge().isUseSoon }
                    if !rest.isEmpty {
                        Section { rows(rest, showLocation: false) } header: {
                            header(loc.title, items: rest.flatMap(\.items))
                        }
                    }
                }
                staplesSection(parts.staples)
            case .location(let loc):
                // Staples have their own place (bottom of All), not a location tab.
                let here = items.filter { $0.location == loc && !$0.isStaple }
                let parts = PantryGrouping.sections(here)
                if here.isEmpty {
                    Text("Nothing in the \(loc.title.lowercased()) yet.").foregroundStyle(.secondary)
                } else {
                    expiredSection(parts.expired)
                    let groups = PantryGrouping.groups(parts.regular, sort: sort)
                    if !groups.isEmpty {
                        Section { rows(groups, showLocation: false) } header: {
                            header("\(parts.regular.count) item\(parts.regular.count == 1 ? "" : "s")", items: parts.regular)
                        }
                    }
                }
            }
        }
    }

    /// Seasonings & Staples: its own place, last on All since it's checked least. A–Z, no badges
    /// unless dated.
    @ViewBuilder
    private func staplesSection(_ staples: [PantryItem]) -> some View {
        if !staples.isEmpty {
            Section {
                rows(PantryGrouping.groups(staples, sort: .name), showLocation: false)
            } header: {
                header("Seasonings & Staples (\(staples.count))", items: staples)
            }
        }
    }

    /// Shown only when something has expired. "Discard all" asks first and can be undone.
    @ViewBuilder
    private func expiredSection(_ expired: [PantryItem]) -> some View {
        if !expired.isEmpty {
            Section {
                rows(PantryGrouping.groups(expired, sort: sort), showLocation: tab == .all)
            } header: {
                if selecting {
                    header("Expired (\(expired.count))", items: expired, color: .red)
                } else {
                    HStack {
                        Text("Expired (\(expired.count))").foregroundStyle(.red)
                        Spacer()
                        Button("Discard all") { confirmDiscardExpired = expired }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.red)
                            .textCase(nil)
                    }
                }
            } footer: {
                Text("Still good? Tap an item to change its date.")
            }
        }
    }

    // MARK: Rows

    @ViewBuilder
    private func rows(_ groups: [PantryGroup], showLocation: Bool) -> some View {
        ForEach(groups) { group in
            if selecting {
                selectableRow(group, showLocation: showLocation)
            } else if group.isGroup {
                Button {
                    withAnimation { toggle(group.id) }
                } label: {
                    PantryRow(name: "\(group.name)  ×\(group.count)", amount: group.amountText,
                              place: showLocation ? (group.earliest.isStaple ? "Staples" : group.location.title) : nil,
                              badge: group.badge(),
                              chevron: expanded.contains(group.id) ? .expanded : .collapsed)
                }
                .foregroundStyle(.primary)
                .swipeActions(edge: .trailing, allowsFullSwipe: true) { swipeButtons(group.earliest) }

                if expanded.contains(group.id) {
                    ForEach(group.items) { item in itemRow(item, showLocation: false, indented: true) }
                }
            } else {
                itemRow(group.earliest, showLocation: showLocation, indented: false)
            }
        }
    }

    /// Select mode: one row per name (a group selects all its batches), with a tick circle.
    private func selectableRow(_ group: PantryGroup, showLocation: Bool) -> some View {
        Button { withAnimation(.easeOut(duration: 0.15)) { toggleSelection(group.items) } } label: {
            HStack(spacing: 12) {
                selectionMark(group.items)
                PantryRow(name: group.isGroup ? "\(group.name)  ×\(group.count)" : group.name,
                          amount: group.isGroup ? group.amountText : QuantityFormat.string(group.earliest.quantity, unit: group.earliest.unit),
                          place: showLocation ? (group.earliest.isStaple ? "Staples" : group.location.title) : nil,
                          badge: group.isGroup ? group.badge() : ExpiryBadge(expiresAt: group.earliest.expiresAt),
                          chevron: nil)
            }
        }
        .foregroundStyle(.primary)
    }

    private func itemRow(_ item: PantryItem, showLocation: Bool, indented: Bool) -> some View {
        Button { editing = item } label: {
            PantryRow(name: item.displayName, amount: QuantityFormat.string(item.quantity, unit: item.unit),
                      place: showLocation ? (item.isStaple ? "Staples" : item.location.title) : nil,
                      badge: ExpiryBadge(expiresAt: item.expiresAt), chevron: nil)
                .padding(.leading, indented ? 20 : 0)
        }
        .foregroundStyle(.primary)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) { swipeButtons(item) }
    }

    /// Swiping left reveals Used and Discard side by side (user's choice, option B).
    /// Used comes first, so a full swipe marks the item used.
    @ViewBuilder
    private func swipeButtons(_ item: PantryItem) -> some View {
        usedButton(item)
        discardButton(item)
    }

    private func usedButton(_ item: PantryItem) -> some View {
        Button { Task { await change(item, to: .used) } } label: { Label("Used", systemImage: "checkmark") }
            .tint(.green)
    }

    private func discardButton(_ item: PantryItem) -> some View {
        Button { Task { await change(item, to: .discarded) } } label: { Label("Discard", systemImage: "trash") }
            .tint(.red)
    }

    private func toggle(_ id: String) {
        if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
    }

    // MARK: Toolbar & undo

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            HStack {
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("Settings")
                Button { showHistory = true } label: { Image(systemName: "clock.arrow.circlepath") }
                    .accessibilityLabel("History")
            }
        }
        // Recipes (F2.1) joins these when it ships.
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                Picker(selection: $sort) {
                    ForEach(PantrySort.allCases) { Text($0.title).tag($0) }
                } label: { Label("Sort by", systemImage: "arrow.up.arrow.down") }
                .pickerStyle(.menu)
                Button { startSelecting() } label: { Label("Select items", systemImage: "checkmark.circle") }
                    .disabled(items.isEmpty)
                Menu {
                    ForEach(StorageLocation.allCases) { loc in
                        let list = ClearScope.location(loc).items(in: items)
                        Button("\(loc.title) (\(list.count))") { startSelecting(list) }.disabled(list.isEmpty)
                    }
                    let staples = ClearScope.staples.items(in: items)
                    Button("Seasonings & Staples (\(staples.count))") { startSelecting(staples) }.disabled(staples.isEmpty)
                    Divider()
                    Button("Everything (\(items.count))") { startSelecting(items) }.disabled(items.isEmpty)
                } label: { Label("Clear", systemImage: "trash") }
            } label: { Image(systemName: "ellipsis.circle") }
            .accessibilityLabel("Sort, select and clear")
            if selecting {
                Button("Done") { stopSelecting() }.fontWeight(.semibold)
            } else {
                Button("Select") { startSelecting() }
                    .disabled(items.isEmpty)
                Button { showScan = true } label: { Image(systemName: "camera") }
                    .accessibilityLabel("Scan")
                    .needsInternet()
                Button { showAdd = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add items")
            }
        }
    }

    @ViewBuilder
    private var undoToast: some View {
        if let notice {
            Label(notice, systemImage: "checkmark.circle.fill")
                .padding()
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                .padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: notice) {
                    try? await Task.sleep(for: .seconds(3))
                    withAnimation { self.notice = nil }
                }
        } else if let undo {
            HStack {
                Text(undo.message).lineLimit(1)
                Spacer()
                Button("Undo") { Task { await revert(undo) } }.fontWeight(.semibold)
            }
            .padding()
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: undo.id) {
                try? await Task.sleep(for: .seconds(5))
                if self.undo?.id == undo.id { withAnimation { self.undo = nil } }
            }
        }
    }

    // MARK: Actions

    private func savedFromScan(_ count: Int) {
        Task { await load() }
        withAnimation { notice = "\(count) item\(count == 1 ? "" : "s") added" }
    }

    private func load() async {
        do {
            items = try await PantryAPI.activeItems()
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        loaded = true
    }

    // MARK: Select mode

    private func startSelecting(_ preselect: [PantryItem] = []) {
        withAnimation {
            selecting = true
            selected = Set(preselect.map(\.id))
            undo = nil
        }
    }

    private func stopSelecting() {
        withAnimation { selecting = false; selected = [] }
    }

    private func toggleSelection(_ list: [PantryItem]) {
        let ids = Set(list.map(\.id))
        if ids.isSubset(of: selected) { selected.subtract(ids) } else { selected.formUnion(ids) }
    }

    /// A section header: the title, and in select mode Select all / Deselect all for its items.
    private func header(_ title: String, items list: [PantryItem], color: Color? = nil) -> some View {
        HStack {
            Text(title).foregroundStyle(color ?? .secondary)
            Spacer()
            if selecting, !list.isEmpty {
                let all = Set(list.map(\.id)).isSubset(of: selected)
                Button(all ? "Deselect all" : "Select all") { withAnimation { toggleSelection(list) } }
                    .font(.subheadline.weight(.semibold))
                    .textCase(nil)
            }
        }
    }

    private func selectionMark(_ list: [PantryItem]) -> some View {
        let ids = Set(list.map(\.id))
        let all = ids.isSubset(of: selected)
        let some = !all && !ids.isDisjoint(with: selected)
        return Image(systemName: all ? "checkmark.circle.fill" : (some ? "minus.circle.fill" : "circle"))
            .font(.title3)
            .foregroundStyle(all || some ? Color.accentColor : Color.secondary.opacity(0.5))
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var selectionBar: some View {
        if selecting {
            let list = items.filter { selected.contains($0.id) }
            VStack(spacing: 10) {
                Text(list.isEmpty ? "Select items to clear" : "\(list.count) selected")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(list.isEmpty ? .secondary : .primary)
                HStack(spacing: 12) {
                    Button { Task { await change(list, to: .used); stopSelecting() } } label: {
                        Label("Used", systemImage: "checkmark").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).tint(.green)
                    Button { Task { await change(list, to: .discarded); stopSelecting() } } label: {
                        Label("Thrown out", systemImage: "trash").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).tint(.red)
                }
                .controlSize(.large)
                .disabled(list.isEmpty)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(.bar)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func change(_ item: PantryItem, to status: PantryItem.Status) async {
        await change([item], to: status)
    }

    /// Removes the rows right away, saves, and offers Undo for 5 s.
    private func change(_ list: [PantryItem], to status: PantryItem.Status) async {
        let ids = Set(list.map(\.id))
        withAnimation { items.removeAll { ids.contains($0.id) } }
        do {
            try await PantryAPI.setStatus(Array(ids), status)
            withAnimation { undo = UndoAction(items: list, status: status) }
        } catch {
            actionError = error.localizedDescription
            await load()
        }
    }

    private func revert(_ action: UndoAction) async {
        withAnimation { undo = nil }
        do {
            try await PantryAPI.setStatus(action.items.map(\.id), .active)
        } catch {
            actionError = error.localizedDescription
        }
        await load()
    }

    /// Icon in a fixed-width column, text after it, the pair centred in the button: the icons
    /// and the text line up from one button to the next.
    private func emptyLabel(_ title: String, icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).frame(width: 24)
            Text(title)
        }
        .frame(width: emptyLabelWidth, alignment: .leading)
        .frame(maxWidth: .infinity)
    }
}

/// One pantry row: name, amount, optional location, expiry badge.
private struct PantryRow: View {
    enum Chevron { case collapsed, expanded }

    let name: String
    let amount: String
    /// "Fridge", "Staples"… shown in mixed lists (search, Use these first, Expired).
    let place: String?
    let badge: ExpiryBadge
    let chevron: Chevron?

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                Text(place.map { "\(amount) · \($0)" } ?? amount)
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            BadgeView(badge: badge)
            if let chevron {
                Image(systemName: chevron == .expanded ? "chevron.down" : "chevron.right")
                    .font(.caption).foregroundStyle(.tertiary)
            }
        }
        .contentShape(Rectangle())
    }
}

private struct BadgeView: View {
    let badge: ExpiryBadge

    var body: some View {
        switch badge {
        case .later, .none:
            if let label = badge.label {
                Text(label).font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text("No expiry").font(.caption).foregroundStyle(.tertiary)
            }
        default:
            Text(badge.label ?? "")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(color.opacity(0.18), in: Capsule())
                .foregroundStyle(color)
        }
    }

    private var color: Color {
        switch badge {
        case .expired: .red
        case .today, .tomorrow: .orange
        default: .yellow
        }
    }
}
