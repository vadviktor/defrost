import Foundation
import Sentry
import DefrostCore

enum SentrySetup {
    static func startIfConfigured() {
        guard let dsn = resolveDsn(), !dsn.isEmpty else {
            return
        }

        let shortVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"

        SentrySDK.start { options in
            options.dsn = dsn
            options.sendDefaultPii = false
            options.releaseName = "defrost-macos@\(shortVersion)"
            #if DEBUG
            options.environment = "development"
            options.tracesSampleRate = 1.0
            #else
            options.environment = "production"
            options.tracesSampleRate = 0.2
            #endif

            options.beforeSend = { event in
                if let msg = event.message?.formatted {
                    event.message = SentryMessage(formatted: SentryScrubber.scrub(msg))
                }
                if let exceptions = event.exceptions {
                    for ex in exceptions {
                        ex.value = SentryScrubber.scrub(ex.value)
                    }
                }
                if let crumbs = event.breadcrumbs {
                    for crumb in crumbs {
                        if let text = crumb.message {
                            crumb.message = SentryScrubber.scrub(text)
                        }
                    }
                }
                return event
            }
        }

        SentrySDK.configureScope { scope in
            scope.setTag(value: "Defrost", key: "app.name")
            scope.setTag(value: "macos-swiftui", key: "app.platform")
        }
    }

    private static func resolveDsn() -> String? {
        if let envDsn = ProcessInfo.processInfo.environment["SENTRY_DSN"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !envDsn.isEmpty,
           !envDsn.hasPrefix("op://") {
            return envDsn
        }

        if let plistDsn = Bundle.main.object(forInfoDictionaryKey: "SentryDSN") as? String {
            let trimmed = plistDsn.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !trimmed.contains("$(") {
                return trimmed
            }
        }

        return nil
    }
}
