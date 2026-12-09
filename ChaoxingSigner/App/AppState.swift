import Foundation
import UIKit

@MainActor
final class AppState: ObservableObject {
    let store = AccountStore()
    let location = LocationProvider()
    let coordinator = SignCoordinator()
    private let client = ChaoxingClient()

    @Published var activities: [SignActivity] = []
    @Published var loadingActivities = false
    @Published var lastError: String?
    @Published var selectedAccountID: UUID?

    var currentAccount: Account? {
        if let id = selectedAccountID, let a = store.accounts.first(where: { $0.id == id }) {
            return a
        }
        return store.activeAccounts.first
    }

    func login(fid: Int, phone: String, password: String) async throws -> Account {
        var acct = Account()
        acct.fid = fid
        acct.phone = phone
        acct.password = password
        let result = try await client.login(account: acct)
        store.upsert(result)
        selectedAccountID = result.id
        await reloadActivities()
        return result
    }

    func reloadActivities() async {
        guard let account = currentAccount, account.isLoggedIn else {
            activities = []
            return
        }
        loadingActivities = true
        defer { loadingActivities = false }
        do {
            activities = try await loadActivities(for: account)
            lastError = nil
        } catch ChaoxingError.sessionOutdated {
            // 服务端返回了登录页：存了密码就自动重登一次，再拉一遍
            guard !account.password.isEmpty else {
                report(.sessionOutdated, account: account, activity: "拉取活动列表")
                return
            }
            do {
                let fresh = try await client.login(account: account)
                store.upsert(fresh)
                selectedAccountID = fresh.id
                activities = try await loadActivities(for: fresh)
                lastError = nil
                coordinator.append(SignLogEntry(account: account.displayName,
                                                activity: "会话保活",
                                                message: "会话已过期，已用保存的密码自动重新登录",
                                                success: true))
            } catch let e as ChaoxingError {
                report(e, account: account, activity: "自动重新登录")
            } catch {
                lastError = "自动重新登录失败：\(error.localizedDescription)"
            }
        } catch let e as ChaoxingError {
            report(e, account: account, activity: "拉取活动列表")
        } catch {
            lastError = "拉取活动列表失败：\(error.localizedDescription)"
            coordinator.append(SignLogEntry(account: account.displayName,
                                            activity: "拉取活动列表",
                                            message: lastError ?? "",
                                            success: false))
        }
    }

    /// 装 cookie → 拉列表 → 回写刷新后的 cookie
    private func loadActivities(for account: Account) async throws -> [SignActivity] {
        await CookieVault.shared.install(account.cookies)
        var acct = account
        let list = try await client.fetchActivities(account: acct)
        acct.cookies = await CookieVault.shared.snapshot()
        store.upsert(acct)
        return list.sorted { $0.startDate > $1.startDate }
    }

    /// 把会话失效和其它错误分开说清楚，同时写进日志页
    private func report(_ e: ChaoxingError, account: Account, activity: String) {
        let message: String
        switch e {
        case .sessionOutdated:
            message = "登录会话已失效（服务端返回登录页），请到「设置 → 账号」重新登录"
        default:
            message = e.localizedDescription
        }
        lastError = message
        coordinator.append(SignLogEntry(account: account.displayName,
                                        activity: activity,
                                        message: message,
                                        success: false))
    }

    func signNow(activity: SignActivity, options: SignOptions) async -> SignOutcome? {
        guard let account = currentAccount else { return nil }
        let loc = options.useLocation ? location.snapshot(useMockData: store.useMockLocation) : nil
        let outcome = await coordinator.sign(account: account,
                                             activity: activity,
                                             options: options,
                                             location: loc,
                                             nameOverride: store.nameOverride)
        var message = SignCoordinator.describe(outcome.event)
        if !outcome.event.isSuccess {
            message += " " + SignCoordinator.trace(outcome)
        }
        coordinator.append(SignLogEntry(account: account.displayName,
                                        activity: activity.title,
                                        message: message,
                                        success: outcome.event.isSuccess))
        await reloadActivities()
        return outcome
    }
}