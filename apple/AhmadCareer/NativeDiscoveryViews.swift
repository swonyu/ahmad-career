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
    @State private var showingCurrentSearchApply = false
    private enum SearchField: Hashable { case keywords, location }
    @FocusState private var focusedField: SearchField?
    var body: some View {
      ScrollViewReader { scroll in
        NativeList {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(l10n("Job title or keyword"))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("discovery.keywords.caption")
                    HStack(spacing: 12) {
                        Image(systemName: "magnifyingglass").foregroundStyle(NativeDesign.muted).accessibilityHidden(true)
                        TextField(l10n("Job title or keyword"), text: $discovery.query.keywords)
                            .focused($focusedField, equals: .keywords).submitLabel(.search).onSubmit { beginSearch() }
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("discovery.keywords")
                    }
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
                VStack(alignment: .leading, spacing: 4) {
                    Text(l10n("Location text (optional)"))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("discovery.location.caption")
                    HStack(spacing: 12) {
                        Image(systemName: "location").foregroundStyle(NativeDesign.muted).accessibilityHidden(true)
                        TextField(l10n("Location text (optional)"), text: $discovery.query.location)
                            .focused($focusedField, equals: .location).submitLabel(.search).onSubmit { beginSearch() }
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("discovery.location")
                    }
                }
                Toggle(isOn: $discovery.query.remoteOnly) {
                    Text(l10n("Remote roles only"))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .accessibilityIdentifier("discovery.remote")
                if discovery.isSearching {
                    ProgressView {
                        Text(l10n("Checking your employer boards…"))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityIdentifier("discovery.searchProgress")
                    Button(role: .cancel) { discovery.cancelSearch() } label: {
                        Text(l10n("Cancel search"))
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityIdentifier("discovery.cancel")
                } else {
                    Button(action: beginSearch) {
                        Label {
                            Text(l10n("Search jobs"))
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "magnifyingglass")
                        }
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }.accessibilityIdentifier("discovery.search")
                }
                Button { focusedField = nil; choosingBoards = true } label: {
                    Label {
                        Text(l10n(boardLabel))
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "building.2")
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }.accessibilityIdentifier("discovery.chooseBoards")
            } footer: {
                Text(l10n("Search sends only these words and board choices to the public discovery service. No account, application profile or CV is sent. Remote wording does not establish where you can legally work."))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("discovery.searchPrivacy")
            }
            Section {
                if let url = MobileApplicationPolicy.linkedInJobSearchURL(keywords: discovery.query.keywords, location: discovery.query.location) {
                    Link(destination: url) {
                        Label {
                            Text(l10n("Search LinkedIn"))
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "arrow.up.right.square")
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .accessibilityIdentifier("discovery.linkedin")
                } else {
                    Text(l10n("Shorten your search to 120 characters and location to 100 characters to open LinkedIn."))
                        .font(.footnote).foregroundStyle(NativeDesign.danger).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("discovery.linkedinIssue")
                }
            } footer: {
                Text(l10n("Opens LinkedIn with only your keyword and location text. LinkedIn manages its own sign-in and applications. Career Finder does not read your LinkedIn account or verify applications submitted there."))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("discovery.linkedinPrivacy")
            }
            if let error = discovery.error {
                Section {
                    Label(l10n.message(error), systemImage: "exclamationmark.circle")
                        .font(.subheadline).fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .ignore).accessibilityLabel(l10n.message(error))
                        .accessibilityAddTraits(.isStaticText).accessibilityIdentifier("discovery.error")
                    Button(action: beginSearch) {
                        Text(l10n("Search again"))
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .disabled(waitingForRetry)
                    .accessibilityIdentifier("discovery.retrySearch")
                    if let retry = discovery.retryAfter {
                        Text(l10n.format("Try again after {0}.", [String(describing: l10n.time(retry))]))
                            .font(.footnote)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("discovery.retryAfter")
                    }
                    if discovery.catalog == nil && !discovery.loadingCatalog && discovery.catalogError == nil {
                        Button { Task { await discovery.loadCatalog() } } label: {
                            Text(l10n("Retry employer directory"))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if discovery.canRetrySubmittedSearch {
                        Button { Task { await discovery.retrySubmittedSearch() } } label: {
                            Text(l10n("Retry this search"))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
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
                    Button { Task { await discovery.loadCatalog() } } label: {
                        Text(l10n("Retry employer directory"))
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .disabled(discovery.loadingCatalog)
                    .accessibilityIdentifier("discovery.retryCatalog")
                }
            }
            if let notice = discovery.storageNotice {
                Section {
                    Label(l10n(notice), systemImage: "exclamationmark.triangle")
                        .font(.footnote).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("discovery.storageNotice")
                    Button(action: discovery.retrySavedSearch) {
                        Text(l10n(discovery.savedSearchRestoreBlocked ? "Retry previous search" : "Retry saving search"))
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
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
                            Text(l10n("New since my last search"))
                                .font(.headline)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("discovery.newSince")
                            Text(l10n.format(discovery.newJobCount == 1 ? "{0} role new to this search" : "{0} roles new to this search", [String(discovery.newJobCount)]))
                                .font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("discovery.newCount")
                            Text(l10n("First seen in this search, based on history saved on this phone."))
                                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            Button { discovery.showNewOnly.toggle() } label: {
                                HStack {
                                    Text(l10n("New only"))
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 8)
                                    Image(systemName: discovery.showNewOnly ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(NativeDesign.accent)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(!discovery.alertMatchIDs.isEmpty)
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
                    DisclosureGroup {
                        ForEach(page.sources) { source in
                            VStack(alignment: .leading, spacing: 5) {
                                Label {
                                    Text(source.name).fixedSize(horizontal: false, vertical: true)
                                } icon: {
                                    Image(systemName: source.status == "unavailable" ? "exclamationmark.circle" : source.status == "stale" ? "clock" : "building.2")
                                }
                                .font(.subheadline.weight(.semibold))
                                Text(sourceLine(source)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                if let message = source.error?.message { Text(l10n(message)).font(.caption).fixedSize(horizontal: false, vertical: true) }
                                if let identity = DiscoveryPolicy.canonicalBoard(source.boardUrl) {
                                    boardFallback(identity, label: l10n.format("Open employer board for {0}", [source.name]))
                                }
                            }
                            .padding(.vertical, 4)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("discovery.coverage.board.\(source.id)")
                        }
                        if discovery.error == nil && discovery.canRetrySubmittedSearch && (page.status == "partial" || page.status == "unavailable") {
                            Button { Task { await discovery.retrySubmittedSearch() } } label: {
                                Text(l10n("Retry this search"))
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .disabled(waitingForRetry)
                            .accessibilityIdentifier("discovery.retry")
                        }
                        Text(l10n(page.notice))
                            .font(.footnote).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("discovery.coverage.notice")
                    } label: {
                        Text(l10n("Employer coverage and freshness"))
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .accessibilityIdentifier("discovery.coverage")
                } header: {
                    Text(discovery.showNewOnly || !discovery.alertMatchIDs.isEmpty
                         ? l10n.format("{0} of {1} shown", [String(discovery.visibleJobs.count), String(discovery.jobs.count)])
                         : l10n.format("Opportunities to review · {0}", [String(discovery.jobs.count)]))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("discovery.results.heading")
                }
            }
            Section {
                if discovery.jobs.isEmpty {
                    emptyState
                    if discovery.canSuggestRiyadhBoard {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(l10n("The suggested boards found no matches. Search Tamara's public board with these filters."))
                                .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            Button {
                                focusedField = nil
                                Task { await discovery.searchSuggestedRiyadhBoard() }
                            } label: {
                                Label(l10n("Search Tamara's board"), systemImage: "building.2")
                                    .frame(minHeight: 44)
                            }
                            .accessibilityIdentifier("discovery.riyadhBoardSuggestion")
                        }
                    }
                    if displayedEmptyStatus != nil && !discovery.isSearching {
                        Button { choosingBoards = true } label: {
                            Text(l10n("Choose employer boards"))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityIdentifier("discovery.empty.chooseBoards")
                    }
                } else {
                    Button {
                        focusedField = nil
                        showingCurrentSearchApply = true
                    } label: {
                        Label(l10n(discovery.alertMatchIDs.isEmpty
                                  ? (applications.submissionAvailable ? "Auto Apply to current results" : "Review current results")
                                  : (applications.submissionAvailable ? "Auto Apply to shown matches" : "Review shown matches")),
                              systemImage: applications.submissionAvailable ? "paperplane" : "list.bullet.rectangle")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .disabled(discovery.isSearching)
                    .accessibilityIdentifier("discovery.currentSearchApply")
                    if discovery.showNewOnly && discovery.visibleJobs.isEmpty {
                        Text(l10n("No openings are new in the results compared.")).fixedSize(horizontal: false, vertical: true)
                        Button { discovery.showNewOnly = false } label: {
                            Text(l10n("Show all results"))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityIdentifier("discovery.showAll")
                    }
                    if !discovery.alertMatchIDs.isEmpty {
                        Button { discovery.clearAlertFocus() } label: {
                            Text(l10n("Show all results"))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityIdentifier("discovery.alert.showAll")
                    }
                    ForEach(discovery.visibleJobs) { job in
                        NavigationLink { NativeDiscoveryJobDetail(job: job) } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                if discovery.newJobIDs.contains(job.id) || discovery.alertMatchIDs.contains(job.id) {
                                    Label(l10n("New to this search"), systemImage: "sparkle")
                                        .font(.caption.weight(.semibold)).foregroundStyle(NativeDesign.accent)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .accessibilityIdentifier("discovery.new.\(job.id)")
                                }
                                Text(job.title).font(.headline).fixedSize(horizontal: false, vertical: true)
                                Text(job.company).font(.subheadline).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(job.location.isEmpty ? l10n("Location not specified") : job.location).font(.caption).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                if job.remote == true {
                                    Label(l10n("Remote wording found"), systemImage: "globe").font(.caption)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                if job.stale || discovery.restoredResults {
                                    Label(l10n("Previous result · check employer"), systemImage: "clock").font(.caption).foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }.padding(.vertical, 6)
                        }.accessibilityIdentifier("discovery.job.\(job.id)")
                    }
                    if discovery.canLoadMore {
                        Button { Task { await discovery.search(more: true) } } label: {
                            Text(l10n("Load more results"))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityIdentifier("discovery.loadMore")
                    }
                }
            }
            if discovery.page != nil || searchAlerts.watch != nil || searchAlerts.storageProblem || searchAlerts.statusKey != nil {
                Section {
                    if let watch = searchAlerts.watch {
                        VStack(alignment: .leading, spacing: 4) {
                            Label {
                                Text(l10n(watchingCurrentSearch ? "Watching this search" : "Watching a previous search"))
                                    .fixedSize(horizontal: false, vertical: true)
                            } icon: {
                                Image(systemName: "bell.badge")
                            }
                            .font(.subheadline.weight(.semibold))
                            Text(nativeDiscoverySummary(watch.query, appCopy: { l10n($0) }))
                            Text(watchedEmployerNames(watch))
                        }
                        .font(.footnote).fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("discovery.alerts.watchedSummary")
                        Button {
                            Task { await searchAlerts.openWatchedSearch(in: discovery) }
                        } label: {
                            Text(l10n("View watched search"))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .disabled(waitingForRetry)
                        .accessibilityIdentifier("discovery.alerts.view")
                        Button(role: .destructive) {
                            Task { await searchAlerts.stopWatching() }
                        } label: {
                            Text(l10n("Stop watching"))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .disabled(searchAlerts.busy)
                        .accessibilityIdentifier("discovery.alerts.disable")
                        if discovery.watchableQuery != nil && !watchingCurrentSearch {
                            Button {
                                Task { await searchAlerts.startWatching(discovery) }
                            } label: {
                                Text(l10n("Watch these results instead"))
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .disabled(searchAlerts.busy)
                            .accessibilityIdentifier("discovery.alerts.replace")
                        }
                    } else if discovery.watchableQuery != nil && !searchAlerts.storageProblem {
                        Button {
                            Task { await searchAlerts.startWatching(discovery) }
                        } label: {
                            Text(l10n("Notify me about new matches"))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .disabled(searchAlerts.busy)
                        .accessibilityIdentifier("discovery.alerts.enable")
                    } else if !searchAlerts.storageProblem {
                        Text(l10n("Complete a successful search before turning on job alerts."))
                            .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("discovery.alerts.needsSearch")
                    }
                    if searchAlerts.busy {
                        ProgressView {
                            Text(l10n("Checking watched search for new matches…"))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityIdentifier("discovery.alerts.checking")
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
                        Button(role: .destructive) {
                            Task { await searchAlerts.stopWatching() }
                        } label: {
                            Text(l10n("Clear unreadable watch"))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityIdentifier("discovery.alerts.clear")
                    }
                    if searchAlerts.permission == .denied {
                        if searchAlerts.watch != nil {
                            Text(l10n("Notifications are off in iPhone Settings. This watch is paused."))
                                .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("discovery.alerts.paused")
                        }
                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        } label: {
                            Text(l10n("Open iPhone Settings"))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityIdentifier("discovery.alerts.settings")
                    }
                } header: {
                    Text(l10n("New job alerts"))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("discovery.alerts.heading")
                } footer: {
                    Text(l10n("Checks are eligible about every six hours. iPhone may refresh in the background, or the app checks when you reopen it. Timing is not guaranteed. Only your search words and selected public boards are sent."))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("discovery.alerts.schedule")
                }.id("discovery.alerts.section")
            }
        }
        .listStyle(.insetGrouped).scrollDismissesKeyboard(.interactively)
        .navigationTitle(l10n("Search jobs")).navigationBarTitleDisplayMode(.inline)
        .task { await discovery.loadCatalog() }
        .sheet(isPresented: $choosingBoards) { NativeDiscoveryBoards() }
        .navigationDestination(isPresented: $showingCurrentSearchApply) {
            NativeCurrentSearchApply(discovery: discovery, applications: applications)
        }
        .toolbar {
            if discovery.page != nil || searchAlerts.watch != nil || searchAlerts.storageProblem || searchAlerts.statusKey != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        focusedField = nil
                        withAnimation { scroll.scrollTo("discovery.alerts.section", anchor: .top) }
                    } label: {
                        Label(l10n("New job alerts"), systemImage: "bell.badge")
                            .frame(minWidth: 44, minHeight: 44)
                            .accessibilityLabel(l10n("New job alerts"))
                    }.accessibilityIdentifier("discovery.alerts.shortcut")
                }
            }
            ToolbarItemGroup(placement: .keyboard) {
                Button(action: beginSearch) {
                    Text(l10n("Search jobs"))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: 44)
                }
                .disabled(discovery.isSearching).accessibilityIdentifier("discovery.keyboardSearch")
                Spacer()
                Button { focusedField = nil } label: {
                    Text(l10n("Done typing"))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("discovery.keyboardDone")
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
    private func watchedEmployerNames(_ watch: SearchAlertWatch) -> String {
        let names = watch.sources.map { id in
            let name = discovery.catalog?.sources.first { $0.id == id }?.name
                ?? discovery.page?.sources.first { $0.id == id }?.name
            return "\u{2068}" + (name ?? discovery.boardDisplay(id)) + "\u{2069}"
        }
        return names.formatted(.list(type: .and).locale(l10n.locale))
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
                        Label {
                            Text(l10n("Use suggested boards"))
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: discovery.query.sources.isEmpty ? "checkmark.circle.fill" : "circle")
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .accessibilityIdentifier("discovery.suggestedBoards")
                    if let choice = discovery.saudiEmployerChoice() {
                        let title = l10n(discovery.query.sources.isEmpty ? "Select Saudi employers only" : "Add Saudi employers")
                        let arabic = l10n.locale.language.languageCode?.identifier == "ar"
                        let names = choice.names.map { "\u{2068}" + $0 + "\u{2069}" }
                            .joined(separator: arabic ? "، " : ", ")
                        Button { discovery.selectSaudiEmployers() } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(title).fixedSize(horizontal: false, vertical: true)
                                Text(names).font(.footnote).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .accessibilityLabel(title + " · " + names)
                        .accessibilityIdentifier("discovery.saudiEmployers")
                    }
                    Text(l10n("Select up to four boards to replace the suggestions."))
                        .font(.footnote).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("discovery.boardLimit")
                }
                if let catalog = discovery.catalog {
                    Section(l10n("Choose employers")) {
                        ForEach(catalog.sources) { source in
                            Button { discovery.toggleSource(source.id) } label: {
                                HStack(alignment: .top) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(source.name).foregroundStyle(.primary)
                                            .fixedSize(horizontal: false, vertical: true)
                                        Text(l10n(source.provider == "greenhouse" ? "Greenhouse board" : "Lever board")).font(.caption).foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer(minLength: 8)
                                    Image(systemName: discovery.boardSelected(source.id) ? "checkmark.circle.fill" : "circle")
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .padding(.vertical, 4)
                            }
                            .accessibilityValue(l10n(discovery.boardSelected(source.id) ? "Selected" : "Not selected"))
                            .accessibilityIdentifier("discovery.boardChoice.\(source.id)")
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
                    Text(l10n("Public employer board URL"))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("discovery.boardURL.caption")
                    TextField(l10n("Public employer board URL"), text: $boardURL).keyboardType(.URL)
                        .focused($enteringBoard).submitLabel(.done).onSubmit(addBoard)
                        .frame(minHeight: 44)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("discovery.boardURL")
                    Button(action: addBoard) {
                        Text(l10n("Add this board"))
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .disabled(boardURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("discovery.addBoard")
                } header: {
                    Text(l10n("Add an employer board"))
                        .fixedSize(horizontal: false, vertical: true)
                } footer: {
                    Text(l10n("Paste a Greenhouse or Lever board or job link, then tap Search jobs."))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("discovery.boardPaste")
                }
                if let issue = discovery.catalogError, discovery.catalog == nil {
                    Section {
                        Text(l10n(issue)).font(.footnote).foregroundStyle(NativeDesign.danger).fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("discovery.catalogError")
                        Button { Task { await discovery.loadCatalog() } } label: {
                            Text(l10n("Retry employer directory"))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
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
                Text(job.company).font(.headline).fixedSize(horizontal: false, vertical: true)
                Label {
                    Text(job.location.isEmpty ? l10n("Location not specified") : job.location)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "mappin")
                }
                if job.remote == true {
                    Label {
                        Text(l10n("Remote wording found · confirm eligible locations"))
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "globe")
                    }
                    .accessibilityIdentifier("discovery.job.remoteConfirm")
                }
                if job.stale {
                    Label {
                        Text(l10n("Earlier result · confirm the posting is still open"))
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "clock")
                    }
                }
            }
            if !job.summary.isEmpty {
                Section(l10n("From the employer posting")) {
                    Text(job.summary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
            Section {
                if saved {
                    Label {
                        Text(l10n("Saved for application review"))
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "checkmark.circle")
                    }
                    .accessibilityIdentifier("discovery.saved")
                    if let saved = applications.jobs.first(where: { MobileApplicationPolicy.jobIdentity($0["url"]?.string ?? "") == MobileApplicationPolicy.jobIdentity(job.url) }),
                       let id = saved["id"]?.string {
                        NavigationLink { NativeSavedApplicationDetail(id: id) } label: {
                            Text(l10n("Track this opportunity"))
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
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
                        Label {
                            Text(l10n("Save opportunity"))
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "bookmark")
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                        .buttonStyle(.plain).foregroundStyle(NativeDesign.accent)
                        .disabled(applications.busy).accessibilityIdentifier("discovery.saveOpportunity")
                }
                if let saveMessage {
                    Text(l10n(saveMessage)).font(.footnote).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let url = MobileApplicationPolicy.jobURL(job.url) {
                    Link(destination: url) {
                        Label {
                            Text(l10n("Open employer posting"))
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "arrow.up.right.square")
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .accessibilityIdentifier("discovery.job.openPosting")
                    NativeJobShare(title: job.title, company: job.company, sourceName: job.sourceName, link: job.url)
                }
            } footer: {
                Text(l10n("Saving copies this public link and role details into your application workspace. It does not send your profile or submit an application. Confirm qualifications, pay, work authorization and location with the employer."))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("discovery.job.saveNotice")
            }
            Section {
                jobFact("Employer board", job.sourceName, identifier: "discovery.job.employerBoard")
                jobFact("Provider", job.provider == "greenhouse" ? "Greenhouse" : "Lever", identifier: "discovery.job.provider")
                if let checked = ApplicationReviewPolicy.date(job.checkedAt) {
                    jobFact("Checked", l10n.date(checked, includeTime: true), identifier: "discovery.job.checked")
                }
                if let published = job.publishedAt.flatMap(ApplicationReviewPolicy.date) {
                    jobFact("Published", l10n.date(published), identifier: "discovery.job.published")
                }
                Text(l10n("This is a public lead, not a verified personal fit score. A listing may change or close after it was checked."))
                    .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } header: {
                Text(l10n("Source and freshness"))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("discovery.job.sourceHeading")
            }
        }.listStyle(.insetGrouped).navigationTitle(l10n("Opportunity")).navigationBarTitleDisplayMode(.inline)
    }

    private func jobFact(_ title: String, _ value: String, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(l10n(title)).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(value).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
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
            DisclosureGroup {
                Text(text)
                    .font(.subheadline).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("jobShare.preview")
                ShareLink(item: text) {
                    Label {
                        Text(l10n("Share job link"))
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .accessibilityIdentifier("jobShare.send")
            } label: {
                Text(l10n("Share job with a friend"))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .accessibilityIdentifier("jobShare.disclosure")
        } else {
            Text(l10n("Sharing is disabled for this link. Use a public job posting link without private access details."))
                .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

@MainActor private final class CurrentSearchReviewOwner {
    private(set) var token = UUID()
    func invalidate() { token = UUID() }
}

/// The user's consent binds to one captured result set. Every batch still gets the
/// existing immutable payload review and its own explicit approval.
private struct NativeCurrentSearchApply: View {
    @NativeLocalization private var l10n
    @ObservedObject var discovery: CareerDiscoveryStore
    @ObservedObject var applications: NativeApplicationsStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var snapshot: CurrentSearchApplicationSnapshot?
    @State private var collectionTask: Task<Void, Never>?
    @State private var reviewOwner = CurrentSearchReviewOwner()
    @State private var collecting = false
    @State private var preparing = false
    @State private var issue: String?
    @State private var consent = false
    @State private var stopped = false
    @State private var frozenTargets: [DiscoveryJob] = []
    @State private var capturedProfile: PhoneApplicationProfile?
    @State private var capturedRevision: Int?
    @State private var capturedContext: PhoneWorkspaceActionContext?
    @State private var completedIdentities = Set<String>()
    @State private var skippedIdentities = Set<String>()
    @State private var blockedReasons: [String: String] = [:]
    @State private var submittedIdentities = Set<String>()
    @State private var submittedPlanIDs = Set<String>()
    @State private var submittedPlanExpected: [String: Int] = [:]
    @State private var activeBatch: [DiscoveryJob] = []
    @State private var readyInBatch = 0
    @State private var reviewSheet = false

    private var reviewSurface: Color {
        colorScheme == .dark ? Color(red: 21 / 255, green: 29 / 255, blue: 50 / 255) : NativeDesign.surface
    }
    private var reviewLine: Color {
        colorScheme == .dark ? Color(red: 58 / 255, green: 69 / 255, blue: 99 / 255) : NativeDesign.border
    }
    private var reviewAccent: Color {
        colorScheme == .dark ? Color(red: 169 / 255, green: 142 / 255, blue: 245 / 255) : NativeDesign.accent
    }
    private var reviewMuted: Color { colorScheme == .dark ? NativeDesign.muted : .secondary }
    private var metricPair: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(spacing: 12))
    }

    private func metric(_ count: Int, title: String, spoken: String, icon: String, identifier: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: icon)
                .font(.system(.title2, design: .rounded))
                .frame(width: 34)
                .foregroundStyle(reviewAccent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(String(count))
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .foregroundStyle(NativeDesign.text)
                Text(l10n(title))
                    .font(.subheadline)
                    .foregroundStyle(reviewMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 76, maxHeight: .infinity, alignment: .leading)
        .background(reviewSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(reviewLine, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityIdentifier(identifier)
    }

    private func identity(_ job: DiscoveryJob) -> String { MobileApplicationPolicy.jobIdentity(job.url) }
    private func unique(_ jobs: [DiscoveryJob]) -> [DiscoveryJob] {
        var seen = Set<String>()
        return jobs.filter { seen.insert(identity($0)).inserted }
    }
    private var uniqueSupported: [DiscoveryJob] { unique(snapshot?.supported ?? []) }
    private var uniqueJobs: [DiscoveryJob] {
        let supported = uniqueSupported
        let supportedIDs = Set(supported.map(identity))
        return supported + unique((snapshot?.jobs ?? []).filter { !supportedIDs.contains(identity($0)) })
    }
    private func savedJob(_ job: DiscoveryJob) -> [String: ApplicationValue]? {
        applications.jobs.first { MobileApplicationPolicy.jobIdentity($0["url"]?.string ?? "") == identity(job) }
    }
    private func needsHostedSave(_ job: DiscoveryJob) -> Bool {
        guard let saved = savedJob(job) else { return true }
        return saved["localOnly"]?.bool == true
    }
    private var candidates: [DiscoveryJob] {
        uniqueSupported.filter { !applications.hasPriorApplicationOrMarked(url: $0.url) }
    }
    private var priorCount: Int {
        uniqueSupported.filter { applications.hasPriorApplicationOrMarked(url: $0.url) }.count
    }
    private var preflightTargets: [DiscoveryJob] { frozenTargets.isEmpty ? candidates : pending }
    private var preflightNewJobs: Int { preflightTargets.filter(needsHostedSave).count }
    private var newPhoneJobs: Int { preflightTargets.filter { savedJob($0) == nil }.count }
    private var capacityReady: Bool {
        guard applications.hasFreshWorkspace, let usage = applications.currentSearchWorkspaceUsage else { return false }
        return newPhoneJobs <= applications.remainingPhoneJobSlots
            && usage.fits(newJobs: preflightNewJobs, candidates: preflightTargets.count)
    }
    private var effectiveSupportedCount: Int {
        guard applications.submissionAvailable, applications.hasFreshWorkspace else { return 0 }
        return uniqueSupported.count
    }
    private var duplicateCount: Int {
        guard let snapshot else { return 0 }
        return snapshot.jobs.count - uniqueJobs.count
    }
    private var pending: [DiscoveryJob] {
        frozenTargets.filter { !completedIdentities.contains(identity($0)) }
    }
    private var nextBatch: [DiscoveryJob] { Array(pending.prefix(20)) }
    private var frozenContextCurrent: Bool {
        guard let snapshot, let capturedProfile, let capturedContext else { return false }
        return discovery.currentScope == snapshot.scope && discovery.query == snapshot.query
            && discovery.searchRevision == snapshot.searchRevision
            && applications.workspaceScope == snapshot.scope
            && applications.workspaceActionContext.connection == capturedContext.connection
            && applications.profile == capturedProfile && applications.revision == capturedRevision
            && !applications.profileNeedsSync && !applications.profileEditing
    }
    private var unresolvedSubmission: Bool {
        if !applications.activePlanIDs.isEmpty || applications.approvalResultUnconfirmed { return true }
        for planID in submittedPlanIDs {
            let rows = applications.attempts.filter { $0["planId"]?.string == planID }
            if rows.count < (submittedPlanExpected[planID] ?? 1)
                || rows.contains(where: { !["confirmed", "rejected", "cancelled"].contains($0["state"]?.string ?? "") }) {
                return true
            }
        }
        return applications.attempts.contains { row in
            guard let url = row["url"]?.string,
                  submittedIdentities.contains(MobileApplicationPolicy.jobIdentity(url)) else { return false }
            return ["ready", "dispatching", "uncertain", "rate_limited"].contains(row["state"]?.string ?? "")
        }
    }
    private var canPrepare: Bool {
        consent && !stopped && !preparing && !applications.busy && frozenContextCurrent
            && applications.hasFreshWorkspace && applications.submissionAvailable
            && applications.plan == nil && applications.availableReviews.isEmpty
            && applications.selected.isEmpty && !unresolvedSubmission && capacityReady && !nextBatch.isEmpty
            && !applications.reconciliationRequired && !applications.recoveryIntegrityFailed
    }
    private var manualLinkJobs: [DiscoveryJob] {
        guard snapshot != nil else { return [] }
        if !frozenTargets.isEmpty && pending.isEmpty {
            return uniqueJobs.filter { !CurrentSearchApplicationPolicy.canPrepare($0)
                || skippedIdentities.contains(identity($0)) }
        }
        if !applications.submissionAvailable || !capacityReady { return uniqueJobs }
        return uniqueJobs.filter { !CurrentSearchApplicationPolicy.canPrepare($0)
            || skippedIdentities.contains(identity($0)) }
    }

    var body: some View {
        NativeList {
                if collecting {
                    Section {
                        ProgressView(l10n("Collecting every page of this search…"))
                        Button(l10n("Stop collecting"), role: .cancel) { collectionTask?.cancel() }
                            .accessibilityIdentifier("discovery.currentSearchApply.cancelCollect")
                    }
                } else if snapshot == nil {
                    Section {
                        Button(l10n("Collect results again")) { beginCollection() }
                            .accessibilityIdentifier("discovery.currentSearchApply.retryCollect")
                    }
                }
                if let issue, snapshot == nil {
                    Section {
                        Label(l10n.message(issue), systemImage: "exclamationmark.triangle")
                            .foregroundStyle(NativeDesign.danger).fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("discovery.currentSearchApply.issue")
                    }
                }
                if let snapshot {
                    Section {
                        VStack(alignment: .leading, spacing: 12) {
                            Image(systemName: "doc.text.magnifyingglass")
                                .font(.system(size: 38, weight: .light))
                                .foregroundStyle(reviewAccent)
                                .accessibilityHidden(true)
                            Text(l10n("Review this search"))
                                .font(.largeTitle.weight(.bold))
                                .foregroundStyle(NativeDesign.text)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityAddTraits(.isHeader)
                            Text(nativeDiscoverySummary(snapshot.query, appCopy: { l10n($0) }))
                                .font(.subheadline)
                                .foregroundStyle(reviewMuted)
                                .fixedSize(horizontal: false, vertical: true)
                            metricPair {
                                metric(snapshot.totalMatches, title: "Results",
                                       spoken: snapshot.limitsToShownMatches
                                           ? l10n.format("{0} of {1} shown", [String(snapshot.totalMatches), String(max(snapshot.totalMatches, discovery.jobs.count))])
                                           : l10n.format("Current search · {0} results", [String(snapshot.totalMatches)]),
                                       icon: "magnifyingglass", identifier: "discovery.currentSearchApply.results")
                                metric(effectiveSupportedCount, title: "Auto Apply support",
                                       spoken: l10n.format("{0} with verified Auto Apply support", [String(effectiveSupportedCount)]),
                                       icon: "checkmark.circle", identifier: "discovery.currentSearchApply.supported")
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            metricPair {
                                metric(uniqueJobs.count - effectiveSupportedCount, title: "Employer website",
                                       spoken: l10n.format("{0} need the employer website", [String(uniqueJobs.count - effectiveSupportedCount)]),
                                       icon: "person.crop.circle", identifier: "discovery.currentSearchApply.manual")
                                metric(priorCount, title: "Prior attempts",
                                       spoken: l10n.format("{0} already applied or attempted", [String(priorCount)]),
                                       icon: "clock.arrow.circlepath", identifier: "discovery.currentSearchApply.prior")
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            if effectiveSupportedCount > 0 && !applications.profileNeedsSync {
                                HStack(spacing: 14) {
                                    Image(systemName: "doc.richtext")
                                        .font(.title2)
                                        .foregroundStyle(reviewAccent)
                                        .accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(applications.profile.resumeName.isEmpty
                                             ? l10n("No PDF selected") : applications.profile.resumeName)
                                            .font(.headline)
                                            .foregroundStyle(NativeDesign.text)
                                            .fixedSize(horizontal: false, vertical: true)
                                        Text(l10n("CV in your profile"))
                                            .font(.footnote)
                                            .foregroundStyle(reviewMuted)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(14)
                                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                                .background(reviewSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .strokeBorder(reviewLine, lineWidth: 1))
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("discovery.currentSearchApply.profileCV")
                            }
                            Text(l10n(snapshot.limitsToShownMatches
                                      ? "Only the shown matches are included."
                                      : "Only the results in this search are included."))
                                .font(.footnote)
                                .foregroundStyle(reviewMuted)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("discovery.currentSearchApply.scope")
                            if duplicateCount > 0 {
                                Text(l10n.format("Duplicate postings in this search · {0}", [String(duplicateCount)]))
                                    .font(.footnote)
                                    .foregroundStyle(reviewMuted)
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))
                        .listRowBackground(Color.clear)
                    }
                    if !applications.submissionAvailable || !applications.hasFreshWorkspace {
                        Section {
                            Label {
                                Text(l10n("No verified Auto Apply connection is active. Use the employer links below."))
                                    .fixedSize(horizontal: false, vertical: true)
                            } icon: {
                                Image(systemName: "info.circle")
                            }
                            .accessibilityIdentifier("discovery.currentSearchApply.manualNotice")
                            if let issue {
                                Label(l10n.message(issue), systemImage: "exclamationmark.triangle")
                                    .foregroundStyle(NativeDesign.danger).fixedSize(horizontal: false, vertical: true)
                                    .accessibilityIdentifier("discovery.currentSearchApply.issue")
                            }
                        }
                    } else {
                        Section {
                            if frozenTargets.isEmpty && !stopped {
                                Toggle(l10n("I consent to prepare this exact set for review. Nothing is sent until I approve each batch."), isOn: $consent)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .tint(reviewAccent)
                                    .accessibilityIdentifier("discovery.currentSearchApply.consent")
                            }
                            if !frozenTargets.isEmpty {
                                Text(l10n.format("{0} remain", [String(pending.count)]))
                                    .accessibilityIdentifier("discovery.currentSearchApply.remaining")
                                Text(l10n.format("Approved for processing · {0}", [String(submittedIdentities.count)]))
                                    .accessibilityIdentifier("discovery.currentSearchApply.approved")
                                Text(l10n.format("Skipped · {0}", [String(skippedIdentities.count)]))
                            }
                            if !preflightTargets.isEmpty && applications.currentSearchWorkspaceUsage == nil {
                                Text(l10n(snapshot.limitsToShownMatches
                                          ? "Workspace capacity is unavailable. Refresh before preparing the shown matches."
                                          : "Workspace capacity is unavailable. Refresh before preparing this complete search."))
                                    .font(.footnote).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                                    .accessibilityIdentifier("discovery.currentSearchApply.capacityUnknown")
                                Button(l10n("Refresh application status")) { Task { await applications.refresh() } }
                                    .disabled(applications.busy)
                            } else if !preflightTargets.isEmpty && !capacityReady,
                                      let usage = applications.currentSearchWorkspaceUsage {
                                Text(l10n.format(snapshot.limitsToShownMatches
                                                 ? "The shown matches need {0} new saved jobs, {1} reviews and up to {2} attempts."
                                                 : "This search needs {0} new saved jobs, {1} reviews and up to {2} attempts.",
                                    [String(preflightNewJobs), String((preflightTargets.count + 19) / 20), String(preflightTargets.count)]))
                                    .font(.footnote).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                                    .accessibilityIdentifier("discovery.currentSearchApply.capacityNeeded")
                                Text(l10n.format("Remaining capacity: {0} jobs, {1} reviews, {2} workspace attempts and {3} service attempts.",
                                    [String(usage.remainingJobs), String(usage.remainingPlans), String(usage.remainingAttempts),
                                     String(usage.remainingServiceAttempts)]))
                                    .font(.footnote).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                                    .accessibilityIdentifier("discovery.currentSearchApply.capacityRefused")
                                if newPhoneJobs > applications.remainingPhoneJobSlots {
                                    Text(l10n.format("New links needed on this iPhone: {0}. Available spaces: {1}.",
                                        [String(newPhoneJobs), String(applications.remainingPhoneJobSlots)]))
                                        .font(.footnote).fixedSize(horizontal: false, vertical: true)
                                        .accessibilityIdentifier("discovery.currentSearchApply.phoneCapacity")
                                }
                                Button(l10n("Refresh application status")) { Task { await applications.refresh() } }
                                    .disabled(applications.busy)
                            }
                            if !frozenTargets.isEmpty && !frozenContextCurrent {
                                Text(l10n("Your profile, CV, connection or search changed. Start this review again."))
                                    .font(.footnote).foregroundStyle(NativeDesign.danger).fixedSize(horizontal: false, vertical: true)
                                    .accessibilityIdentifier("discovery.currentSearchApply.issue")
                            } else if unresolvedSubmission {
                                Text(l10n("Wait for current application receipts before preparing another batch."))
                                    .font(.footnote).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                                Button(l10n("Refresh application status")) { Task { await applications.refresh() } }
                                    .disabled(applications.busy)
                            } else if applications.plan != nil || !applications.availableReviews.isEmpty || !applications.selected.isEmpty {
                                Text(l10n("Complete or stop the existing review in Apply before starting another batch."))
                                    .font(.footnote).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                            }
                            if !activeBatch.isEmpty && applications.plan != nil {
                                Button(l10n("Review this batch")) { reviewSheet = true }
                                    .font(.headline)
                                    .frame(maxWidth: .infinity, minHeight: 52)
                                    .foregroundStyle(NativeDesign.actionText)
                                    .background(reviewAccent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .buttonStyle(.plain)
                                    .disabled(applications.busy)
                                    .accessibilityIdentifier("discovery.currentSearchApply.review")
                            } else if !stopped && (frozenTargets.isEmpty ? !candidates.isEmpty : !pending.isEmpty) {
                                Button {
                                    Task { await prepareNext() }
                                } label: {
                                    HStack(spacing: 10) {
                                        if preparing { ProgressView().tint(NativeDesign.actionText) }
                                        else { Image(systemName: "doc.text.magnifyingglass") }
                                        Text(l10n("Prepare next batch · up to 20"))
                                            .font(.headline)
                                            .fixedSize(horizontal: false, vertical: true)
                                        Spacer(minLength: 0)
                                        Image(systemName: "arrow.forward")
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                                    .foregroundStyle(NativeDesign.actionText)
                                    .padding(.horizontal, 14)
                                    .background(reviewAccent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .disabled(preparing || !applications.submissionAvailable || !applications.hasFreshWorkspace
                                    || !consent || stopped || !capacityReady || (!frozenTargets.isEmpty && !canPrepare)
                                    || (frozenTargets.isEmpty && (applications.busy || applications.plan != nil
                                        || !applications.availableReviews.isEmpty || !applications.activePlanIDs.isEmpty
                                        || !applications.selected.isEmpty || applications.approvalResultUnconfirmed
                                        || applications.reconciliationRequired || applications.recoveryIntegrityFailed
                                        || discovery.query != snapshot.query || discovery.currentScope != snapshot.scope
                                        || discovery.searchRevision != snapshot.searchRevision)))
                                .accessibilityIdentifier("discovery.currentSearchApply.prepare")
                            }
                            if let issue, frozenContextCurrent {
                                Label(l10n.message(issue), systemImage: "exclamationmark.triangle")
                                    .foregroundStyle(NativeDesign.danger).fixedSize(horizontal: false, vertical: true)
                                    .accessibilityIdentifier("discovery.currentSearchApply.issue")
                            }
                            if !frozenTargets.isEmpty && !stopped {
                                Button(l10n("Stop this run"), role: .destructive) { Task { await stopRun() } }
                                    .disabled(preparing || applications.busy)
                                    .accessibilityIdentifier("discovery.currentSearchApply.stop")
                            }
                        }
                    }
                    if !manualLinkJobs.isEmpty {
                        Section {
                            ForEach(manualLinkJobs) { job in
                                if let url = MobileApplicationPolicy.jobURL(job.url) {
                                    Link(destination: url) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(job.title).font(.subheadline.weight(.semibold))
                                                .fixedSize(horizontal: false, vertical: true)
                                            Text(job.company).font(.caption).foregroundStyle(.secondary)
                                                .fixedSize(horizontal: false, vertical: true)
                                            if let reason = blockedReasons[identity(job)] {
                                                Text(OfficialReceiptCopy.display(reason, arabic: l10n.locale.language.languageCode?.identifier == "ar", translate: { l10n($0) }, format: { l10n.format($0, $1) }, fallback: { l10n.message($0) })).font(.caption).foregroundStyle(.secondary)
                                                    .fixedSize(horizontal: false, vertical: true)
                                            }
                                        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    }.accessibilityIdentifier("discovery.currentSearchApply.employer.\(job.id)")
                                }
                            }
                        } header: {
                            Text(l10n("Open employer posting"))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(snapshot == nil ? l10n("Review this search") : "")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $reviewSheet, onDismiss: {
                if !activeBatch.isEmpty && applications.plan == nil { stopped = true }
            }) {
                NativeApplicationReview(model: applications, manualAppliedURLs: [], onSubmitted: { planID, reviewedReady, reviewedBlocked in
                    submittedPlanIDs.insert(planID)
                    // The reviewed plan can disappear after the acknowledged POST; the
                    // prepared batch remains available independently.
                    let preparedIdentities = Set(activeBatch.map(identity))
                    let acceptedReady = reviewedReady.intersection(preparedIdentities)
                    submittedPlanExpected[planID] = acceptedReady.count
                    submittedIdentities.formUnion(acceptedReady)
                    completedIdentities.formUnion(activeBatch.map(identity))
                    skippedIdentities.formUnion(activeBatch.filter { !acceptedReady.contains(identity($0)) }.map(identity))
                    blockedReasons.merge(reviewedBlocked) { _, new in new }
                    activeBatch = []; readyInBatch = 0
                    applications.selected = []
                })
            }
            .onChange(of: applications.approvalResultUnconfirmed) { uncertain in
                if uncertain { stopped = true; reviewOwner.invalidate() }
            }
            .onAppear { beginCollection() }
            .onDisappear {
                collectionTask?.cancel()
                if !reviewSheet {
                    reviewOwner.invalidate()
                    Task { await applications.retireLostSearchReview() }
                }
            }
    }

    @MainActor private func beginCollection() {
        guard snapshot == nil && !collecting else { return }
        collecting = true; issue = nil
        collectionTask = Task {
            do {
                let result = try await discovery.currentSearchApplicationSnapshot()
                if !Task.isCancelled { snapshot = result }
            } catch {
                if !Task.isCancelled { issue = error.localizedDescription }
            }
            collecting = false; collectionTask = nil
        }
    }

    @MainActor private func prepareNext() async {
        let owner = reviewOwner, ownerToken = reviewOwner.token
        func stillOwned() -> Bool { owner.token == ownerToken && !Task.isCancelled }
        guard let snapshot, consent, !stopped, !preparing, !applications.busy,
              applications.hasFreshWorkspace, applications.workspaceScope == snapshot.scope,
              discovery.currentScope == snapshot.scope, discovery.query == snapshot.query,
              discovery.searchRevision == snapshot.searchRevision else { return }
        guard applications.selected.isEmpty, applications.plan == nil, applications.availableReviews.isEmpty,
              applications.activePlanIDs.isEmpty, !applications.approvalResultUnconfirmed,
              !applications.reconciliationRequired, !applications.recoveryIntegrityFailed else { return }
        preparing = true; issue = nil
        defer { preparing = false }
        let refreshed = await applications.refresh()
        guard refreshed, stillOwned(), applications.submissionAvailable, applications.hasFreshWorkspace,
              applications.workspaceScope == snapshot.scope,
              discovery.currentScope == snapshot.scope, discovery.query == snapshot.query,
              discovery.searchRevision == snapshot.searchRevision else {
            issue = "No verified Auto Apply connection is active. Use the employer links below."; return
        }
        if frozenTargets.isEmpty {
            frozenTargets = candidates
            capturedProfile = applications.profile
            capturedRevision = applications.revision
            capturedContext = applications.workspaceActionContext
        }
        guard stillOwned(), frozenContextCurrent, applications.selected.isEmpty, applications.plan == nil,
              applications.availableReviews.isEmpty, applications.activePlanIDs.isEmpty,
              !applications.approvalResultUnconfirmed, !applications.reconciliationRequired,
              !applications.recoveryIntegrityFailed else {
            issue = "Your profile, CV, connection or search changed. Start this review again."; return
        }
        for job in pending where applications.hasPriorApplicationOrMarked(url: job.url) {
            completedIdentities.insert(identity(job))
            skippedIdentities.insert(identity(job))
        }
        guard !pending.isEmpty else { return }
        guard capacityReady else {
            issue = applications.currentSearchWorkspaceUsage == nil
                ? "Workspace capacity is unavailable. Refresh before preparing this complete search."
                : "This batch could not be prepared. No application was sent."
            return
        }
        let batch = nextBatch
        guard !batch.isEmpty else { return }
        for job in batch where savedJob(job) == nil {
            guard stillOwned(), frozenContextCurrent, applications.hasFreshWorkspace else {
                issue = "Your profile, CV, connection or search changed. Start this review again."; return
            }
            let saved = await applications.addJob(url: job.url, title: job.title, company: job.company,
                location: job.location, country: job.country ?? "", sourceName: job.sourceName, checkedAt: job.checkedAt)
            guard saved, stillOwned(), frozenContextCurrent, let row = savedJob(job), row["localOnly"]?.bool != true else {
                issue = applications.message ?? "This batch could not be prepared. No application was sent."; return
            }
        }
        guard stillOwned(), frozenContextCurrent, applications.hasFreshWorkspace else {
            issue = "Your profile, CV, connection or search changed. Start this review again."; return
        }
        let ids = batch.compactMap { savedJob($0)?["id"]?.string }
        guard ids.count == batch.count, Set(ids).count == ids.count else {
            issue = "This batch could not be prepared. No application was sent."; return
        }
        applications.selected = Set(ids)
        let selectionRevision = applications.selectionRevision
        let searchStore = discovery, searchRevision = snapshot.searchRevision
        let searchScope = snapshot.scope, searchQuery = snapshot.query
        let currentSearch: @MainActor () -> Bool = { [weak owner, weak searchStore] in
            guard let owner, let searchStore else { return false }
            return owner.token == ownerToken && !Task.isCancelled
                && searchStore.searchRevision == searchRevision
                && searchStore.currentScope == searchScope && searchStore.query == searchQuery
        }
        await applications.prepare(searchStillCurrent: currentSearch)
        guard stillOwned(), frozenContextCurrent, let plan = applications.plan, let planID = plan["id"]?.string,
              let items = plan["items"]?.array.map(\.object), items.count == batch.count,
              Set(items.compactMap { $0["job"]?.object["url"]?.string.map(MobileApplicationPolicy.jobIdentity) }) == Set(batch.map(identity)) else {
            await applications.retireLostSearchReview()
            if applications.plan == nil {
                applications.clearCurrentSearchSelection(Set(ids), revision: selectionRevision)
            }
            issue = applications.message ?? "This batch could not be prepared. No application was sent."
            return
        }
        activeBatch = batch
        readyInBatch = items.filter { ApplicationReviewPolicy.eligible($0) }.count
        if readyInBatch == 0 {
            for item in items {
                if let url = item["job"]?.object["url"]?.string {
                    blockedReasons[MobileApplicationPolicy.jobIdentity(url)] =
                        item["reason"]?.string ?? "Complete this application on the employer's website."
                }
            }
            await applications.stopReview(planID)
            guard applications.plan == nil else { issue = applications.message; stopped = true; return }
            completedIdentities.formUnion(batch.map(identity))
            skippedIdentities.formUnion(batch.map(identity))
            activeBatch = []; applications.selected = []
        } else { reviewSheet = true }
    }

    @MainActor private func stopRun() async {
        stopped = true
        reviewOwner.invalidate()
        collectionTask?.cancel()
        await applications.retireLostSearchReview()
        guard let capturedContext,
              applications.workspaceScope == capturedContext.scope,
              applications.workspaceActionContext.connection == capturedContext.connection else { return }
        if let id = applications.plan?["id"]?.string, !activeBatch.isEmpty { await applications.stopReview(id) }
        for id in submittedPlanIDs where applications.activePlanIDs.contains(id) {
            await applications.stopReview(id)
        }
    }
}
#endif
