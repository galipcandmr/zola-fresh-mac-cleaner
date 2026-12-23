import Foundation

/// Every cleaner module shown in the app. Each Cleaners/*.swift file exposes `static var all`.
enum ModuleRegistry {
    static var all: [CleanerModule] {
        SystemCleaners.all
        + BrowserCleaners.all
        + CreativeCleaners.all
        + AppCleaners.all
        + DeveloperCleaners.all
    }
}
