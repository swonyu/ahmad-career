/// Localize app-owned defaults only. Explicit search text is user content, even
/// when it happens to equal an English label used for an empty field.
func nativeDiscoverySummary(_ query: DiscoveryQuery, appCopy: (String) -> String) -> String {
    [query.keywords.isEmpty ? appCopy("All roles") : query.keywords,
     query.location.isEmpty ? appCopy("Any location") : query.location,
     appCopy(query.remoteOnly ? "Remote evidence" : "Any work arrangement")].joined(separator: " · ")
}

#if os(iOS)
import SwiftUI
import UIKit

struct NativeDiscoveryScreen: View {
    @NativeLocalization private var l10n
    @EnvironmentObject private var discovery: CareerDiscoveryStore
    @EnvironmentObject private var applications: NativeApplicationsStore
    @ObservedObject private var searchAlerts = CareerSearchAlerts.shared
    @State private var choosingBoards = false
    @State private var profileRolesExpanded = false
    @State private var searchClock = Date()
    @State private var linkedInOpenable = true
    private enum SearchField: Hashable { case keywords, location }
    @FocusState private var focusedField: SearchField?
    var body: some View {
      ScrollViewReader { scroll in
        NativeList {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "magnifyingglass").foregroundStyle(NativeDesign.muted).accessibilityHidden(true)
                    TextField(l10n("Job title or keyword"), text: $discovery.query.keywords)
                        .focused($focusedField, equals: .keywords).submitLabel(.search).onSubmit { beginSearch() }
                        .accessibilityIdentifier("discovery.keywords")
                }
                if !profileRoleShortcuts.isEmpty {
                    Button { focusedField = nil; profileRolesExpanded.toggle() } label: {
                        Label(l10n("Choose a job title from your saved profile"), systemImage: profileRolesExpanded ? "chevron.up" : "chevron.down")
                            .fixedSize(horizontal: false, vertical: true).frame(minHeight: 44)
                    }.accessibilityIdentifier("discovery.profileRoles")
                        .accessibilityValue(l10n(profileRolesExpanded ? "Expanded" : "Collapsed"))
                    if profileRolesExpanded {
                        ForEach(Array(profileRoleShortcuts.enumerated()), id: \.offset) { index, role in
                            Button(role) { discovery.query.keywords = role; focusedField = nil }
                                .frame(minHeight: 44).accessibilityIdentifier("discovery.profileRole.\(index)")
                        }
                        Text(l10n("This fills the job title only. Choose Search jobs to run the search."))
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack(spacing: 12) {
                    Image(systemName: "location").foregroundStyle(NativeDesign.muted).accessibilityHidden(true)
                    TextField(l10n("Location text (optional)"), text: $discovery.query.location)
                        .focused($focusedField, equals: .location).submitLabel(.search).onSubmit { beginSearch() }
                        .accessibilityIdentifier("discovery.location")
                }
                Toggle(l10n("Remote roles only"), isOn: $discovery.query.remoteOnly)
                    .accessibilityIdentifier("discovery.remote")
                Button { focusedField = nil; choosingBoards = true } label: {
                    Label(l10n(boardLabel), systemImage: "building.2")
                }.accessibilityIdentifier("discovery.chooseBoards")
                if discovery.isSearching {
                    ProgressView(l10n("Checking your employer boards…"))
                    Button(l10n("Cancel search"), role: .cancel) { discovery.cancelSearch() }
                        .accessibilityIdentifier("discovery.cancel")
                } else {
                    Button(action: beginSearch) {
                        Label(l10n("Search jobs"), systemImage: "magnifyingglass").font(.headline).padding(.vertical, 6)
                    }.accessibilityIdentifier("discovery.search")
                }
            } footer: {
                Text(l10n("Search sends only these words and board choices to the public discovery service. No account, application profile or CV is sent. Remote wording does not establish where you can legally work."))
            }
            Section {
                if let url = MobileApplicationPolicy.linkedInJobSearchURL(keywords: discovery.query.keywords, location: discovery.query.location) {
                    Link(destination: url) { Label(l10n("Search LinkedIn"), systemImage: "arrow.up.right.square") }
                        .accessibilityIdentifier("discovery.linkedin")
                } else {
                    Text(l10n("Shorten your search to 120 characters and location to 100 characters to open LinkedIn."))
                        .font(.footnote).foregroundStyle(NativeDesign.danger).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("discovery.linkedinIssue")
                }
            } footer: {
                Text(l10n("Opens LinkedIn with only your keyword and location text. LinkedIn manages its own sign-in and applications. Career Finder does not read your LinkedIn account or verify applications submitted there."))
            }
            if let error = discovery.error {
                Section {
                    Label(l10n.message(error), systemImage: "exclamationmark.circle")
                        .font(.subheadline).fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .ignore).accessibilityLabel(l10n.message(error))
                        .accessibilityAddTraits(.isStaticText).accessibilityIdentifier("discovery.error")
                    Button(l10n("Search again"), action: beginSearch)
                        .frame(minHeight: 44)
                        .disabled(waitingForRetry)
                        .accessibilityIdentifier("discovery.retrySearch")
                    if let retry = discovery.retryAfter {
                        Text(l10n.format("Try again after {0}.", [String(describing: l10n.time(retry))])).font(.footnote)
                    }
                    if discovery.catalog == nil && !discovery.loadingCatalog && discovery.catalogError == nil {
                        Button(l10n("Retry employer directory")) { Task { await discovery.loadCatalog() } }
                    }
                    if discovery.canRetrySubmittedSearch {
                        Button(l10n("Retry this search")) { Task { await discovery.retrySubmittedSearch() } }
                            .disabled(waitingForRetry)
                            .accessibilityIdentifier("discovery.retry")
                    }
                    if discovery.page == nil {
                        ForEach(discovery.recoveryBoardFallbacks) { identity in
                            boardFallback(identity, label: l10n("Open the employer board"))
                        }
                    }
                }
            }
            if let issue = discovery.catalogError {
                Section {
                    Label(l10n(issue), systemImage: "exclamationmark.circle")
                        .font(.subheadline).foregroundStyle(NativeDesign.danger).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("discovery.catalogError")
                    Button(l10n("Retry employer directory")) { Task { await discovery.loadCatalog() } }
                        .frame(minHeight: 44)
                        .disabled(discovery.loadingCatalog)
                        .accessibilityIdentifier("discovery.retryCatalog")
                }
            }
            if let notice = discovery.storageNotice {
                Section {
                    Label(l10n(notice), systemImage: "exclamationmark.triangle")
                        .font(.footnote).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("discovery.storageNotice")
                    Button(l10n(discovery.savedSearchRestoreBlocked ? "Retry previous search" : "Retry saving search"),
                           action: discovery.retrySavedSearch)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("discovery.retrySavedSearch")
                }
            }
            if let page = discovery.page {
                Section {
                    if discovery.restoredResults || discovery.criteriaChanged {
                        Label(l10n(discovery.criteriaChanged ? "Previous search — update the search to use your current fields." : "Previous results — search again to check availability."), systemImage: "clock.arrow.circlepath")
                            .font(.footnote).foregroundStyle(Color.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("discovery.previousSearchScope")
                    }
                    if let criteria = discovery.lastQuery {
                        Text(nativeDiscoverySummary(criteria, appCopy: { l10n($0) }))
                            .font(.subheadline).fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("discovery.summary")
                    }
                    if discovery.hasSearchComparison {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(l10n("New since my last search")).font(.headline)
                            Text(l10n.format(discovery.newJobCount == 1 ? "{0} role new to this search" : "{0} roles new to this search", [String(discovery.newJobCount)]))
                                .font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("discovery.newCount")
                            Text(l10n("First seen in this search, based on history saved on this phone."))
                                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            Button { discovery.showNewOnly.toggle() } label: {
                                HStack {
                                    Text(l10n("New only"))
                                    Spacer(minLength: 8)
                                    Image(systemName: discovery.showNewOnly ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(NativeDesign.accent)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(l10n("New only"))
                            .accessibilityValue(l10n(discovery.showNewOnly ? "Selected" : "Not selected"))
                            .accessibilityAddTraits(discovery.showNewOnly ? .isSelected : [])
                            .accessibilityIdentifier("discovery.newOnly")
                            if discovery.searchNewResult?.coverageLimited == true {
                                Text(l10n("This count covers the boards we could compare. Other results may need a complete check first."))
                                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    if discovery.searchNewResult?.baselineReset == true {
                        Text(l10n("Older search history reached this phone’s limit. A fresh baseline is kept without marking old openings as new."))
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    DisclosureGroup(l10n("Employer coverage and freshness")) {
                        ForEach(page.sources) { source in
                            VStack(alignment: .leading, spacing: 5) {
                                Label(source.name, systemImage: source.status == "unavailable" ? "exclamationmark.circle" : source.status == "stale" ? "clock" : "building.2")
                                    .font(.subheadline.weight(.semibold))
                                Text(sourceLine(source)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                if let message = source.error?.message { Text(l10n(message)).font(.caption).fixedSize(horizontal: false, vertical: true) }
                                if let identity = DiscoveryPolicy.canonicalBoard(source.boardUrl) {
                                    boardFallback(identity, label: l10n.format("Open employer board for {0}", [source.name]))
                                }
                            }.padding(.vertical, 4).accessibilityElement(children: .combine)
                        }
                        if discovery.error == nil && discovery.canRetrySubmittedSearch && (page.status == "partial" || page.status == "unavailable") {
                            Button(l10n("Retry this search")) { Task { await discovery.retrySubmittedSearch() } }
                                .disabled(waitingForRetry)
                                .accessibilityIdentifier("discovery.retry")
                        }
                        Text(l10n(page.notice)).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text(discovery.showNewOnly ? l10n.format("{0} of {1} shown", [String(discovery.visibleJobs.count), String(discovery.jobs.count)])
                         : l10n.format("Opportunities to review · {0}", [String(discovery.jobs.count)]))
                }
            }
            Section {
                if discovery.jobs.isEmpty {
                    emptyState
                    if displayedEmptyStatus != nil && !discovery.isSearching {
                        Button(l10n("Choose employer boards")) { choosingBoards = true }
                            .accessibilityIdentifier("discovery.empty.chooseBoards")
                    }
                } else {
                    if discovery.showNewOnly && discovery.visibleJobs.isEmpty {
                        Text(l10n("No openings are new in the results compared.")).fixedSize(horizontal: false, vertical: true)
                        Button(l10n("Show all results")) { discovery.showNewOnly = false }
                            .frame(minHeight: 44).accessibilityIdentifier("discovery.showAll")
                    }
                    ForEach(discovery.visibleJobs) { job in
                        NavigationLink { NativeDiscoveryJobDetail(job: job) } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                if discovery.newJobIDs.contains(job.id) {
                                    Label(l10n("New to this search"), systemImage: "sparkle")
                                        .font(.caption.weight(.semibold)).foregroundStyle(NativeDesign.accent)
                                        .accessibilityIdentifier("discovery.new.\(job.id)")
                                }
                                Text(job.title).font(.headline).fixedSize(horizontal: false, vertical: true)
                                Text(job.company).font(.subheadline).foregroundStyle(.secondary)
                                Text(job.location.isEmpty ? l10n("Location not specified") : job.location).font(.caption).foregroundStyle(.secondary)
                                if job.remote == true { Label(l10n("Remote wording found"), systemImage: "globe").font(.caption) }
                                if job.stale || discovery.restoredResults { Label(l10n("Previous result · check employer"), systemImage: "clock").font(.caption).foregroundStyle(.secondary) }
                            }.padding(.vertical, 6)
                        }.accessibilityIdentifier("discovery.job.\(job.id)")
                    }
                    if discovery.canLoadMore {
                        Button(l10n("Load more results")) { Task { await discovery.search(more: true) } }
                            .accessibilityIdentifier("discovery.loadMore")
                    }
                }
            }
            if discovery.page != nil || searchAlerts.watch != nil || searchAlerts.storageProblem || searchAlerts.statusKey != nil {
                Section {
                    if let watch = searchAlerts.watch {
                        Label(l10n(watchingCurrentSearch ? "Watching this search" : "Watching a previous search"), systemImage: "bell.badge")
                            .font(.subheadline.weight(.semibold))
                        Text(nativeDiscoverySummary(watch.query, appCopy: { l10n($0) }))
                            .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Button(l10n("View watched search")) {
                            Task { await searchAlerts.openWatchedSearch(in: discovery) }
                        }
                        .accessibilityIdentifier("discovery.alerts.view")
                        Button(l10n("Stop watching"), role: .destructive) {
                            Task { await searchAlerts.stopWatching() }
                        }
                        .disabled(searchAlerts.busy)
                        .accessibilityIdentifier("discovery.alerts.disable")
                        if discovery.watchableQuery != nil && !watchingCurrentSearch {
                            Button(l10n("Watch these results instead")) {
                                Task { await searchAlerts.startWatching(discovery) }
                            }
                            .disabled(searchAlerts.busy)
                            .accessibilityIdentifier("discovery.alerts.replace")
                        }
                    } else if discovery.watchableQuery != nil && !searchAlerts.storageProblem {
                        Button {
                            Task { await searchAlerts.startWatching(discovery) }
                        } label: {
                            Label(l10n("Notify me about new matches"), systemImage: "bell.badge")
                                .frame(minHeight: 44)
                        }
                        .disabled(searchAlerts.busy)
                        .accessibilityIdentifier("discovery.alerts.enable")
                    } else if !searchAlerts.storageProblem {
                        Text(l10n("Complete a successful search before turning on job alerts."))
                            .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if searchAlerts.busy {
                        ProgressView(l10n("Checking watched search for new matches…"))
                    }
                    if let count = searchAlerts.newCount, count > 0 {
                        Text(count == 1 ? l10n("One new match found in the latest complete check.")
                            : l10n.format("{0} new matches found in the latest complete check.", [String(count)]))
                            .font(.footnote).fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("discovery.alerts.newCount")
                    }
                    if let status = searchAlerts.statusKey {
                        Text(l10n(status)).font(.footnote).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("discovery.alerts.status")
                    }
                    if searchAlerts.storageProblem {
                        Button(l10n("Clear unreadable watch"), role: .destructive) {
                            Task { await searchAlerts.stopWatching() }
                        }.accessibilityIdentifier("discovery.alerts.clear")
                    }
                    if searchAlerts.permission == .denied {
                        Text(l10n("Notifications are off in iPhone Settings. This watch is paused."))
                            .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Button(l10n("Open iPhone Settings")) {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }.accessibilityIdentifier("discovery.alerts.settings")
                    }
                } header: {
                    Text(l10n("New job alerts"))
                } footer: {
                    Text(l10n("Checks are eligible about every six hours. iPhone may refresh in the background, or the app checks when you reopen it. Timing is not guaranteed. Only your search words and selected public boards are sent."))
                }.id("discovery.alerts.section")
            }
        }
        .listStyle(.insetGrouped).scrollDismissesKeyboard(.interactively)
        .navigationTitle(l10n("Search jobs")).navigationBarTitleDisplayMode(.inline)
        .task { await discovery.loadCatalog() }
        .sheet(isPresented: $choosingBoards) { NativeDiscoveryBoards() }
        .toolbar {
            if discovery.page != nil || searchAlerts.watch != nil || searchAlerts.storageProblem || searchAlerts.statusKey != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        focusedField = nil
                        withAnimation { scroll.scrollTo("discovery.alerts.section", anchor: .top) }
                    } label: {
                        Label(l10n("New job alerts"), systemImage: "bell.badge")
                    }.accessibilityIdentifier("discovery.alerts.shortcut")
                }
            }
            ToolbarItemGroup(placement: .keyboard) {
                Button(l10n("Search jobs"), action: beginSearch)
                    .disabled(discovery.isSearching).accessibilityIdentifier("discovery.keyboardSearch")
                Spacer()
                Button(l10n("Done typing")) { focusedField = nil }
            }
        }
        .onChange(of: discovery.error) { issue in
            if let issue { UIAccessibility.post(notification: .announcement, argument: l10n.message(issue)) }
        }
        .onChange(of: discovery.storageNotice) { notice in
            if let notice { UIAccessibility.post(notification: .announcement, argument: l10n(notice)) }
        }
        .onChange(of: discovery.catalogError) { issue in
            if let issue { UIAccessibility.post(notification: .announcement, argument: l10n(issue)) }
        }
        .onChange(of: discovery.query.keywords) { _ in announceLinkedInLimit() }
        .onChange(of: discovery.query.location) { _ in announceLinkedInLimit() }
        .onAppear {
            linkedInOpenable = MobileApplicationPolicy.linkedInJobSearchURL(keywords: discovery.query.keywords, location: discovery.query.location) != nil
        }
        .task(id: discovery.retryAfter) {
            searchClock = Date()
            guard let retry = discovery.retryAfter else { return }
            while !Task.isCancelled {
                let remaining = retry.timeIntervalSince(searchClock)
                guard remaining > 0 else { return }
                // Bound each sleep, not the service's deadline. A long valid wait
                // must never overflow UInt64 or enable retry before it expires.
                let seconds = min(remaining, 60)
                do { try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
                catch { return }
                guard !Task.isCancelled, discovery.retryAfter == retry else { return }
                searchClock = Date()
            }
        }
      }
    }
    private var watchingCurrentSearch: Bool {
        guard let watch = searchAlerts.watch, watch.scope == discovery.currentScope,
              let lastQuery = discovery.lastQuery, let sources = discovery.lastSearchSources,
              sources == watch.sources else { return false }
        return DiscoveryHistoryPolicy.key(for: lastQuery, sourceIDs: sources)
            == DiscoveryHistoryPolicy.key(for: watch.query, sourceIDs: watch.sources)
    }
    private var profileRoleShortcuts: [String] {
        applications.profile.targetRoleShortcuts
    }
    private var waitingForRetry: Bool {
        (discovery.retryAfter ?? .distantPast) > searchClock
    }
    private var boardLabel: String {
        discovery.query.sources.isEmpty ? "Employer boards · suggested selection" : "Employer boards · \(discovery.query.sources.count) selected"
    }
    private func beginSearch() { focusedField = nil; Task { await discovery.search() } }
    private var displayedEmptyStatus: String? {
        if let status = discovery.page?.status { return status }
        if discovery.page == nil, discovery.error != nil, discovery.canRetrySubmittedSearch { return "unavailable" }
        return nil
    }
    private func sourceLine(_ source: DiscoverySourceStatus) -> String {
        let availability = DiscoveryPresentation.sourceAvailabilityKey(status: source.status, restored: discovery.restoredResults)
        var line = l10n(availability) + l10n.format(" · {0} matched", [String(source.matchedCount)])
        if source.limited { line += l10n(" · bounded sample") }
        let stamp = source.checkedAt ?? (discovery.restoredResults ? discovery.page?.generatedAt : nil)
        if let stamp, let parsed = ApplicationReviewPolicy.date(stamp) {
            line += "\n" + l10n.format("Last checked: {0}", [l10n.date(parsed, includeTime: true)])
        }
        return line
    }
    @ViewBuilder private func boardFallback(_ identity: DiscoveryBoardIdentity, label: String) -> some View {
        if let url = URL(string: identity.boardUrl) {
            Link(destination: url) { Label(label, systemImage: "arrow.up.right.square") }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("discovery.board.\(identity.id)")
            Text(identity.boardUrl).font(.caption).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Text(l10n("Opening this public board in your browser does not submit an application or confirm the listings are still open."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func announceLinkedInLimit() {
        let openable = MobileApplicationPolicy.linkedInJobSearchURL(keywords: discovery.query.keywords, location: discovery.query.location) != nil
        if linkedInOpenable && !openable {
            UIAccessibility.post(notification: .announcement, argument: l10n("Shorten your search to 120 characters and location to 100 characters to open LinkedIn."))
        }
        linkedInOpenable = openable
    }
    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "magnifyingglass").font(.title).accessibilityHidden(true)
            Text(l10n(DiscoveryPresentation.emptyTitle(searching: discovery.isSearching, pageStatus: displayedEmptyStatus)))
                .font(.headline).fixedSize(horizontal: false, vertical: true)
            Text(l10n(DiscoveryPresentation.emptyDetail(pageStatus: displayedEmptyStatus)))
                .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.padding(.vertical, 16).accessibilityElement(children: .combine).accessibilityIdentifier("discovery.empty")
    }
}

struct NativeDiscoveryBoards: View {
    @NativeLocalization private var l10n
    @EnvironmentObject private var discovery: CareerDiscoveryStore
    @Environment(\.dismiss) private var dismiss
    @State private var boardURL = ""
    @FocusState private var enteringBoard: Bool

    private func addBoard() {
        enteringBoard = false
        if !boardURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, discovery.addBoard(boardURL) {
            boardURL = ""
        }
    }

    var body: some View {
        NavigationStack {
            NativeForm {
                Section {
                    Button { discovery.useDefaultSources() } label: {
                        Label(l10n("Use suggested boards"), systemImage: discovery.query.sources.isEmpty ? "checkmark.circle.fill" : "circle")
                    }
                    Text(l10n("Select up to four boards to replace the suggestions."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let catalog = discovery.catalog {
                    Section(l10n("Choose employers")) {
                        ForEach(catalog.sources) { source in
                            Button { discovery.toggleSource(source.id) } label: {
                                HStack(alignment: .top) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(source.name).foregroundStyle(.primary)
                                        Text(l10n(source.provider == "greenhouse" ? "Greenhouse board" : "Lever board")).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 8)
                                    Image(systemName: discovery.boardSelected(source.id) ? "checkmark.circle.fill" : "circle")
                                }.padding(.vertical, 4)
                            }.accessibilityValue(l10n(discovery.boardSelected(source.id) ? "Selected" : "Not selected"))
                        }
                    }
                } else if discovery.loadingCatalog { ProgressView(l10n("Loading employer directory")) }
                let known = Set(discovery.catalog?.sources.map(\.id) ?? [])
                let custom = discovery.query.sources.filter { !known.contains($0) }
                if !custom.isEmpty {
                    Section(l10n("Your added boards")) {
                        ForEach(custom, id: \.self) { source in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(discovery.boardDisplay(source)).font(.footnote).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                                Button(l10n("Remove board"), role: .destructive) { discovery.toggleSource(source) }
                            }
                        }
                    }
                }
                Section {
                    TextField(l10n("Public employer board URL"), text: $boardURL).keyboardType(.URL)
                        .focused($enteringBoard).submitLabel(.done).onSubmit(addBoard)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("discovery.boardURL")
                    Button(l10n("Add this board"), action: addBoard)
                        .disabled(boardURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } header: { Text(l10n("Add an employer board")) } footer: {
                    Text(l10n("Supports boards.greenhouse.io, job-boards.greenhouse.io, jobs.lever.co and jobs.eu.lever.co. You can paste a board or a posting on one of those hosts. Adding it does not search until you tap Search jobs."))
                }
                if let issue = discovery.catalogError, discovery.catalog == nil {
                    Section {
                        Text(l10n(issue)).font(.footnote).foregroundStyle(NativeDesign.danger).fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("discovery.catalogError")
                        Button(l10n("Retry employer directory")) { Task { await discovery.loadCatalog() } }
                            .frame(minHeight: 44)
                            .disabled(discovery.loadingCatalog)
                            .accessibilityIdentifier("discovery.retryCatalog")
                    }
                }
                if let issue = discovery.error {
                    Section {
                        Text(l10n.message(issue)).font(.footnote).foregroundStyle(NativeDesign.danger).fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("discovery.boardIssue")
                    }
                }
            }.navigationTitle(l10n("Employer boards")).navigationBarTitleDisplayMode(.inline)
                .task { await discovery.loadCatalog() }
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button(l10n("Done")) { dismiss() } } }
        }
    }
}

private struct NativeDiscoveryJobDetail: View {
    @NativeLocalization private var l10n
    @EnvironmentObject private var applications: NativeApplicationsStore
    @EnvironmentObject private var navigation: NativeCareerNavigation
    let job: DiscoveryJob
    @State private var saveMessage: String?
    private var saved: Bool { applications.containsOpportunity(url: job.url) }
    var body: some View {
        NativeList {
            Section {
                Text(job.title).font(.title2.weight(.bold)).fixedSize(horizontal: false, vertical: true)
                Text(job.company).font(.headline)
                Label(job.location.isEmpty ? l10n("Location not specified") : job.location, systemImage: "mappin")
                if job.remote == true { Label(l10n("Remote wording found · confirm eligible locations"), systemImage: "globe") }
                if job.stale { Label(l10n("Earlier result · confirm the posting is still open"), systemImage: "clock") }
            }
            if !job.summary.isEmpty { Section(l10n("From the employer posting")) { Text(job.summary).textSelection(.enabled) } }
            Section {
                if saved {
                    Label(l10n("Saved for application review"), systemImage: "checkmark.circle").accessibilityIdentifier("discovery.saved")
                    if let saved = applications.jobs.first(where: { MobileApplicationPolicy.jobIdentity($0["url"]?.string ?? "") == MobileApplicationPolicy.jobIdentity(job.url) }),
                       let id = saved["id"]?.string {
                        NavigationLink(l10n("Track this opportunity")) { NativeSavedApplicationDetail(id: id) }
                            .accessibilityIdentifier("discovery.trackOpportunity")
                    }
                } else {
                    Button {
                        Task {
                            _ = await applications.addJob(url: job.url, title: job.title, company: job.company,
                                                         location: job.location, country: job.country ?? "",
                                                         sourceName: job.sourceName, checkedAt: job.checkedAt)
                            saveMessage = applications.message
                        }
                    } label: {
                        Label(l10n("Save opportunity"), systemImage: "bookmark")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                        .buttonStyle(.plain).foregroundStyle(NativeDesign.accent)
                        .disabled(applications.busy).accessibilityIdentifier("discovery.saveOpportunity")
                }
                if let saveMessage { Text(l10n(saveMessage)).font(.footnote).foregroundStyle(.secondary) }
                if let url = MobileApplicationPolicy.jobURL(job.url) {
                    Link(destination: url) { Label(l10n("Open employer posting"), systemImage: "arrow.up.right.square") }
                    NativeJobShare(title: job.title, company: job.company, sourceName: job.sourceName, link: job.url)
                }
            } footer: {
                Text(l10n("Saving copies this public link and role details into your application workspace. It does not send your profile or submit an application. Confirm qualifications, pay, work authorization and location with the employer."))
            }
            Section(l10n("Source and freshness")) {
                LabeledContent(l10n("Employer board"), value: job.sourceName)
                LabeledContent(l10n("Provider"), value: job.provider == "greenhouse" ? "Greenhouse" : "Lever")
                if let checked = ApplicationReviewPolicy.date(job.checkedAt) {
                    LabeledContent(l10n("Checked"), value: l10n.date(checked, includeTime: true))
                }
                if let published = job.publishedAt.flatMap(ApplicationReviewPolicy.date) {
                    LabeledContent(l10n("Published"), value: l10n.date(published))
                }
                Text(l10n("This is a public lead, not a verified personal fit score. A listing may change or close after it was checked."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }.listStyle(.insetGrouped).navigationTitle(l10n("Opportunity")).navigationBarTitleDisplayMode(.inline)
    }
}

struct NativeJobShare: View {
    @NativeLocalization private var l10n
    let title: String
    let company: String
    let sourceName: String?
    let link: String

    var body: some View {
        if let text = MobileApplicationPolicy.jobShareText(title: title, company: company, sourceName: sourceName, link: link) {
            DisclosureGroup(l10n("Share job with a friend")) {
                Text(text)
                    .font(.subheadline).textSelection(.enabled)
                    .accessibilityIdentifier("jobShare.preview")
                ShareLink(item: text) { Label(l10n("Share job link"), systemImage: "square.and.arrow.up") }
                    .accessibilityIdentifier("jobShare.send")
            }
            .accessibilityIdentifier("jobShare.disclosure")
        } else {
            Text(l10n("Sharing is disabled for this link. Use a public job posting link without private access details."))
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}
#endif
