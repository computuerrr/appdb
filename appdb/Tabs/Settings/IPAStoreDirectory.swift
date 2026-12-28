//
//  IPAStoreDirectory.swift
//  appdb
//

import UIKit

private let ipaStoreFavoritesKey = "ipaStoreDirectoryFavorites"

private struct IPAStore {
    let id: String
    let name: String
    let description: String
    let installNotes: String
    let safetyNotes: String
    let urlString: String

    var searchableText: String {
        ["IPA store", name, description, installNotes, safetyNotes].joined(separator: " ")
    }
}

private final class IPAStoreCell: UITableViewCell {
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: .subtitle, reuseIdentifier: reuseIdentifier)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }
}

class IPAStoreDirectory: UITableViewController, UISearchResultsUpdating {

    private let searchController = UISearchController(searchResultsController: nil)
    private let filterControl = UISegmentedControl(items: ["All".localized(), "Saved".localized()])
    private var searchText = ""
    private var showsSavedOnly = false
    private var savedStoreIDs = Set(UserDefaults.standard.stringArray(forKey: ipaStoreFavoritesKey) ?? [])

    private let stores = [
        IPAStore(
            id: "altstore",
            name: "AltStore",
            description: "An alternative app marketplace with curated apps and community sources.",
            installNotes: "Setup and signing requirements vary by region and iOS version.",
            safetyNotes: "Use official instructions and review each source before adding it.",
            urlString: "https://altstore.io/"
        ),
        IPAStore(
            id: "sidestore",
            name: "SideStore",
            description: "An open-source iOS sideloading store that supports community app sources.",
            installNotes: "Initial setup and periodic refresh may be required; check current documentation.",
            safetyNotes: "Only add sources you trust; listings are not a safety guarantee.",
            urlString: "https://sidestore.io/"
        ),
        IPAStore(
            id: "scarlet",
            name: "Scarlet",
            description: "A third-party service for installing IPA apps on iOS.",
            installNotes: "Signing availability can change, and enterprise certificates may be revoked.",
            safetyNotes: "Avoid unofficial mirrors and never enter account details on unverified pages.",
            urlString: "https://usescarlet.com/"
        ),
        IPAStore(
            id: "appdb",
            name: "appdb",
            description: "An iOS app catalog and IPA installation service.",
            installNotes: "Linking and signing requirements depend on the app and current service.",
            safetyNotes: "Review app details and install only content you trust.",
            urlString: "https://appdb.to/"
        )
    ]

    convenience init() {
        if #available(iOS 13.0, *) {
            self.init(style: .insetGrouped)
        } else {
            self.init(style: .grouped)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        title = "IPA Stores".localized()
        tableView.register(IPAStoreCell.self, forCellReuseIdentifier: "store")
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 150
        tableView.cellLayoutMarginsFollowReadableWidth = true
        tableView.theme_separatorColor = Color.borderColor
        tableView.theme_backgroundColor = Color.tableViewBackgroundColor
        view.theme_backgroundColor = Color.tableViewBackgroundColor
        tableView.tableFooterView = UIView()

        filterControl.selectedSegmentIndex = 0
        filterControl.addTarget(self, action: #selector(filterChanged), for: .valueChanged)
        let header = UIView(frame: CGRect(x: 0, y: 0, width: tableView.bounds.width, height: 56))
        filterControl.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(filterControl)
        NSLayoutConstraint.activate([
            filterControl.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            filterControl.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            filterControl.centerYAnchor.constraint(equalTo: header.centerYAnchor)
        ])
        tableView.tableHeaderView = header

        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchBar.placeholder = "Search IPA stores".localized()
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Repositories".localized(), style: .plain, target: self, action: #selector(showRepositories))
        definesPresentationContext = true

        updateEmptyState()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        if let header = tableView.tableHeaderView, header.frame.width != tableView.bounds.width {
            header.frame.size.width = tableView.bounds.width
            tableView.tableHeaderView = header
        }
    }

    private var filteredStores: [IPAStore] {
        let candidates = showsSavedOnly ? stores.filter { savedStoreIDs.contains($0.id) } : stores
        guard !searchText.isEmpty else { return candidates }
        return candidates.filter {
            $0.searchableText.range(of: searchText, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    private func updateEmptyState() {
        guard filteredStores.isEmpty else {
            tableView.backgroundView = nil
            return
        }

        let label = UILabel()
        label.text = showsSavedOnly && searchText.isEmpty
            ? "No saved stores yet".localized()
            : "No stores match your search".localized()
        label.textAlignment = .center
        label.numberOfLines = 0
        label.theme_textColor = Color.darkGray
        label.font = UIFont.preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        tableView.backgroundView = label
    }

    @objc private func filterChanged() {
        showsSavedOnly = filterControl.selectedSegmentIndex == 1
        tableView.reloadData()
        updateEmptyState()
    }

    @objc private func showRepositories() {
        navigationController?.pushViewController(IPARepositoriesController(), animated: true)
    }

    @objc private func toggleSaved(_ sender: UIButton) {
        guard let storeID = sender.accessibilityIdentifier else { return }
        if savedStoreIDs.contains(storeID) {
            savedStoreIDs.remove(storeID)
        } else {
            savedStoreIDs.insert(storeID)
        }
        UserDefaults.standard.set(Array(savedStoreIDs).sorted(), forKey: ipaStoreFavoritesKey)
        tableView.reloadData()
        updateEmptyState()
    }

    func updateSearchResults(for searchController: UISearchController) {
        searchText = searchController.searchBar.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        tableView.reloadData()
        updateEmptyState()
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        filteredStores.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "store", for: indexPath)
        let store = filteredStores[indexPath.row]
        return configure(cell, with: store)
    }

    private func configure(_ cell: UITableViewCell, with store: IPAStore) -> UITableViewCell {
        cell.textLabel?.text = store.name
        cell.textLabel?.font = UIFont.preferredFont(forTextStyle: .headline)
        cell.textLabel?.adjustsFontForContentSizeCategory = true
        cell.textLabel?.numberOfLines = 0
        cell.textLabel?.theme_textColor = Color.title
        cell.detailTextLabel?.text = [
            store.description,
            "\("Install".localized()): \(store.installNotes)",
            "\("Safety".localized()): \(store.safetyNotes)"
        ].joined(separator: "\n\n")
        cell.detailTextLabel?.font = UIFont.preferredFont(forTextStyle: .subheadline)
        cell.detailTextLabel?.adjustsFontForContentSizeCategory = true
        cell.detailTextLabel?.numberOfLines = 0
        cell.detailTextLabel?.theme_textColor = Color.darkGray
        cell.theme_backgroundColor = Color.veryVeryLightGray

        let favoriteButton = UIButton(type: .system)
        favoriteButton.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        favoriteButton.setTitle(savedStoreIDs.contains(store.id) ? "★" : "☆", for: .normal)
        favoriteButton.titleLabel?.font = UIFont.systemFont(ofSize: 24)
        favoriteButton.accessibilityIdentifier = store.id
        favoriteButton.accessibilityLabel = (savedStoreIDs.contains(store.id) ? "Remove from saved".localized() : "Save store".localized())
        favoriteButton.addTarget(self, action: #selector(toggleSaved(_:)), for: .touchUpInside)
        favoriteButton.theme_tintColor = Color.mainTint
        cell.accessoryView = favoriteButton
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let store = filteredStores[indexPath.row]
        guard let url = URL(string: store.urlString) else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        "Editorial picks, not a live popularity ranking. Confirm current iOS support and signing requirements on each official site before installing.".localized()
    }
}
