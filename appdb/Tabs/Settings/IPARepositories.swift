//
//  IPARepositories.swift
//  appdb
//

import UIKit
import Alamofire
import ObjectMapper
import Localize_Swift

private let ipaRepositoryURLsKey = "ipaRepositoryURLs"

private enum IPARepositoryURL {
    static func https(_ value: String) -> URL? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "https",
              components.host != nil,
              components.user == nil,
              components.password == nil else { return nil }
        return components.url
    }
}

private enum IPARepositoryError: LocalizedError {
    case unsupportedFormat
    case noValidApps
    case insecureRedirect

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            return "This source is not a supported AltStore repository".localized()
        case .noValidApps:
            return "This source contains no valid apps".localized()
        case .insecureRedirect:
            return "The source redirected to a non-secure address".localized()
        }
    }
}

private struct IPARepositoryApp {
    let id: Int
    let name: String
    let bundleIdentifier: String
    let developer: String
    let subtitle: String
    let description: String
    let version: String
    let versionDescription: String
    let versionDate: String
    let downloadURL: String
    let iconURL: String
    let screenshotURLs: [String]
    let size: Int64

    init?(json: [String: Any], id: Int) {
        guard let name = json["name"] as? String, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let bundleIdentifier = json["bundleIdentifier"] as? String, !bundleIdentifier.isEmpty else { return nil }

        let versionInfo = (json["versions"] as? [[String: Any]])?.first ?? json
        guard let downloadURL = versionInfo["downloadURL"] as? String,
              IPARepositoryURL.https(downloadURL) != nil else { return nil }

        self.id = id
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        developer = json["developerName"] as? String ?? json["developer"] as? String ?? ""
        subtitle = json["subtitle"] as? String ?? ""
        description = json["localizedDescription"] as? String ?? json["description"] as? String ?? ""
        version = versionInfo["version"] as? String ?? "Unknown".localized()
        versionDescription = versionInfo["localizedDescription"] as? String ?? json["versionDescription"] as? String ?? ""
        versionDate = IPARepositoryApp.normalizedDate(versionInfo["date"] ?? json["versionDate"])
        self.downloadURL = downloadURL
        iconURL = IPARepositoryURL.https(json["iconURL"] as? String ?? "")?.absoluteString ?? ""
        screenshotURLs = json["screenshotURLs"] as? [String] ?? []
        size = (versionInfo["size"] as? NSNumber)?.int64Value ?? 0
    }

    func altStoreApp() -> AltStoreApp? {
        let values: [String: Any] = [
            "id": id,
            "name": name,
            "subtitle": subtitle,
            "version": version,
            "developerName": developer,
            "bundleIdentifier": bundleIdentifier,
            "downloadURL": downloadURL,
            "iconURL": iconURL,
            "localizedDescription": description,
            "versionDescription": versionDescription,
            "versionDate": "0",
            "screenshotURLs": screenshotURLs,
            "size": size,
            "tintColor": "#FFFFFF"
        ]
        guard let app = Mapper<AltStoreApp>().map(JSON: values) else { return nil }
        app.updated = versionDate
        return app
    }

    private static func normalizedDate(_ value: Any?) -> String {
        let date: Date?
        if let number = value as? NSNumber {
            date = Date(timeIntervalSince1970: number.doubleValue)
        } else if let string = value as? String, let timestamp = Double(string) {
            date = Date(timeIntervalSince1970: timestamp)
        } else if let string = value as? String {
            date = ISO8601DateFormatter().date(from: string)
        } else {
            date = nil
        }

        guard let date = date else { return "" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: Localize.currentLanguage())
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

private struct IPARepositoryFeed {
    let name: String
    let apps: [IPARepositoryApp]

    init(data: Data, sourceURL: URL) throws {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawApps = root["apps"] as? [[String: Any]] else {
            throw IPARepositoryError.unsupportedFormat
        }

        guard !rawApps.isEmpty else { throw IPARepositoryError.noValidApps }
        apps = rawApps.enumerated().compactMap { IPARepositoryApp(json: $0.element, id: $0.offset + 1) }
        if apps.isEmpty { throw IPARepositoryError.noValidApps }
        name = (root["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            ?? sourceURL.host
            ?? "Repository".localized()
    }
}

private extension String {
    var nonEmpty: String? {
        isEmpty ? nil : self
    }
}

private enum IPARepositoryService {
    static func fetch(_ url: URL, completion: @escaping (Result<IPARepositoryFeed, Error>) -> Void) {
        AF.request(url).validate().responseData(queue: .main) { response in
            switch response.result {
            case .success(let data):
                guard response.response?.url?.scheme?.lowercased() == "https" else {
                    completion(.failure(IPARepositoryError.insecureRedirect))
                    return
                }
                do {
                    completion(.success(try IPARepositoryFeed(data: data, sourceURL: url)))
                } catch {
                    completion(.failure(error))
                }
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }
}

private final class IPARepositoryCell: UITableViewCell {
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: .subtitle, reuseIdentifier: reuseIdentifier)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }
}

class IPARepositoriesController: UITableViewController {

    private let featuredAppName = "a-Shell"
    private let featuredAppDescription = "A Unix-like terminal for iPhone and iPad. View the official project page and App Store listing."
    private let featuredAppURL = URL(string: "https://holzschu.github.io/a-Shell_iOS/")
    private var repositoryURLs = UserDefaults.standard.stringArray(forKey: ipaRepositoryURLsKey) ?? []
    private var isAddingRepository = false

    convenience init() {
        if #available(iOS 13.0, *) {
            self.init(style: .insetGrouped)
        } else {
            self.init(style: .grouped)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        title = "Repositories".localized()
        tableView.register(IPARepositoryCell.self, forCellReuseIdentifier: "repository")
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 72
        tableView.theme_separatorColor = Color.borderColor
        tableView.theme_backgroundColor = Color.tableViewBackgroundColor
        view.theme_backgroundColor = Color.tableViewBackgroundColor
        tableView.tableFooterView = UIView()
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(addRepository))
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        repositoryURLs = UserDefaults.standard.stringArray(forKey: ipaRepositoryURLsKey) ?? []
        tableView.reloadData()
        tableView.backgroundView = nil
    }

    @objc private func addRepository() {
        let alert = UIAlertController(title: "Add Repository".localized(), message: "Enter an HTTPS AltStore repository URL".localized(), preferredStyle: .alert)
        alert.addTextField { textField in
            textField.placeholder = "https://example.com/source.json"
            textField.keyboardType = .URL
            textField.autocapitalizationType = .none
            textField.autocorrectionType = .no
            textField.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "Cancel".localized(), style: .cancel))
        alert.addAction(UIAlertAction(title: "Add".localized(), style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            guard let text = alert?.textFields?.first?.text,
                  let url = IPARepositoryURL.https(text) else {
                Messages.shared.showError(message: "Enter a valid HTTPS repository URL".localized(), context: .viewController(self))
                return
            }
            self.addRepository(url)
        })
        present(alert, animated: true)
    }

    private func addRepository(_ url: URL) {
        guard !isAddingRepository else { return }
        guard !repositoryURLs.contains(url.absoluteString) else {
            Messages.shared.showError(message: "Repository already added".localized())
            return
        }

        isAddingRepository = true
        navigationItem.rightBarButtonItem?.isEnabled = false
        IPARepositoryService.fetch(url) { [weak self] result in
            guard let self = self else { return }
            self.isAddingRepository = false
            self.navigationItem.rightBarButtonItem?.isEnabled = true

            switch result {
            case .success:
                self.repositoryURLs.append(url.absoluteString)
                UserDefaults.standard.set(self.repositoryURLs, forKey: ipaRepositoryURLsKey)
                self.tableView.reloadData()
                Messages.shared.showSuccess(message: "Repository added".localized(), context: .viewController(self))
            case .failure(let error):
                Messages.shared.showError(message: error.localizedDescription, context: .viewController(self))
            }
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 1 : repositoryURLs.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "repository", for: indexPath)
        if indexPath.section == 0 {
            cell.textLabel?.text = featuredAppName
            cell.detailTextLabel?.text = featuredAppDescription.localized()
            cell.accessoryType = .disclosureIndicator
            cell.textLabel?.theme_textColor = Color.title
            cell.detailTextLabel?.theme_textColor = Color.darkGray
            cell.textLabel?.numberOfLines = 0
            cell.detailTextLabel?.numberOfLines = 0
            cell.theme_backgroundColor = Color.veryVeryLightGray
            return cell
        }

        let rawURL = repositoryURLs[indexPath.row]
        cell.textLabel?.text = URL(string: rawURL)?.host ?? rawURL
        cell.detailTextLabel?.text = rawURL
        cell.textLabel?.numberOfLines = 0
        cell.detailTextLabel?.numberOfLines = 0
        cell.textLabel?.theme_textColor = Color.title
        cell.detailTextLabel?.theme_textColor = Color.darkGray
        cell.accessoryType = .disclosureIndicator
        cell.theme_backgroundColor = Color.veryVeryLightGray
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 0 {
            guard let url = featuredAppURL else { return }
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
            return
        }
        guard repositoryURLs.indices.contains(indexPath.row),
              let url = IPARepositoryURL.https(repositoryURLs[indexPath.row]) else { return }
        navigationController?.pushViewController(IPARepositoryAppsController(url: url), animated: true)
    }

    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        indexPath.section == 1
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 1 else { return nil }
        if repositoryURLs.isEmpty {
            return "Add an AltStore-compatible source to browse its apps".localized()
        }
        return "Only add sources you trust; repository listings are not a safety guarantee.".localized()
    }

    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        guard indexPath.section == 1,
              editingStyle == .delete,
              repositoryURLs.indices.contains(indexPath.row) else { return }
        repositoryURLs.remove(at: indexPath.row)
        UserDefaults.standard.set(repositoryURLs, forKey: ipaRepositoryURLsKey)
        tableView.deleteRows(at: [indexPath], with: .automatic)
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        2
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? "Featured App".localized() : "My Repositories".localized()
    }
}

private final class IPARepositoryAppCell: UITableViewCell {
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: .subtitle, reuseIdentifier: reuseIdentifier)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }
}

private final class IPARepositoryAppsController: UITableViewController, UISearchResultsUpdating {

    private let sourceURL: URL
    private let searchController = UISearchController(searchResultsController: nil)
    private var allApps: [IPARepositoryApp] = []
    private var searchText = ""
    private var isLoading = false
    private var loadError: String?

    init(url: URL) {
        sourceURL = url
        super.init(style: .plain)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        title = sourceURL.host
        tableView.register(IPARepositoryAppCell.self, forCellReuseIdentifier: "app")
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 92
        tableView.theme_separatorColor = Color.borderColor
        tableView.theme_backgroundColor = Color.tableViewBackgroundColor
        view.theme_backgroundColor = Color.tableViewBackgroundColor
        tableView.tableFooterView = UIView()

        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchBar.placeholder = "Search Apps".localized()
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true

        refreshControl = UIRefreshControl()
        refreshControl?.addTarget(self, action: #selector(refreshSource), for: .valueChanged)
        loadSource()
    }

    private var filteredApps: [IPARepositoryApp] {
        guard !searchText.isEmpty else { return allApps }
        return allApps.filter {
            [$0.name, $0.bundleIdentifier, $0.developer, $0.subtitle, $0.description]
                .joined(separator: " ")
                .range(of: searchText, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    @objc private func refreshSource() {
        loadSource()
    }

    private func loadSource() {
        guard !isLoading else { return }
        isLoading = true
        loadError = nil
        updateEmptyState()
        IPARepositoryService.fetch(sourceURL) { [weak self] result in
            guard let self = self else { return }
            self.isLoading = false
            self.refreshControl?.endRefreshing()
            switch result {
            case .success(let feed):
                self.title = feed.name
                self.allApps = feed.apps
            case .failure(let error):
                self.loadError = error.localizedDescription
                if !self.allApps.isEmpty {
                    Messages.shared.showError(message: error.localizedDescription, context: .viewController(self))
                }
            }
            self.tableView.reloadData()
            self.updateEmptyState()
        }
    }

    private func updateEmptyState() {
        guard filteredApps.isEmpty else {
            tableView.backgroundView = nil
            return
        }

        let label = UILabel()
        if isLoading {
            label.text = "Loading repository".localized()
        } else if let error = loadError {
            label.text = "\("Unable to load repository".localized())\n\(error)"
        } else if !searchText.isEmpty {
            label.text = "No apps match your search".localized()
        } else {
            label.text = "No apps in this repository".localized()
        }
        label.textAlignment = .center
        label.numberOfLines = 0
        label.font = UIFont.preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        label.theme_textColor = Color.darkGray
        tableView.backgroundView = label
    }

    func updateSearchResults(for searchController: UISearchController) {
        searchText = searchController.searchBar.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        tableView.reloadData()
        updateEmptyState()
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        filteredApps.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "app", for: indexPath)
        let app = filteredApps[indexPath.row]
        cell.textLabel?.text = app.name
        cell.textLabel?.font = UIFont.preferredFont(forTextStyle: .headline)
        cell.textLabel?.adjustsFontForContentSizeCategory = true
        cell.textLabel?.numberOfLines = 0
        cell.detailTextLabel?.text = [app.developer, app.subtitle, app.version].filter { !$0.isEmpty }.joined(separator: "  ·  ")
        cell.detailTextLabel?.numberOfLines = 0
        cell.detailTextLabel?.theme_textColor = Color.darkGray
        cell.textLabel?.theme_textColor = Color.title
        cell.accessoryType = .disclosureIndicator
        cell.theme_backgroundColor = Color.veryVeryLightGray
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard filteredApps.indices.contains(indexPath.row),
              let app = filteredApps[indexPath.row].altStoreApp() else {
            Messages.shared.showError(message: "Unable to read app details".localized(), context: .viewController(self))
            return
        }
        navigationController?.pushViewController(AltStoreAppDetails(item: app, allowsDownload: true), animated: true)
    }
}
