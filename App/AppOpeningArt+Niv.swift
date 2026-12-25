#if os(iOS)
    import UIKit

    extension AppOpeningArt {
        /// The keys land row by row, the space bar closes them, and the name is typed.
        static var niv: Self {
            .init(
                plays: .onceAfterInstall, name: text(hebrew: "ניב", other: "Niv"), typesName: true,
                launch: .systemBackground,
                paper: [.init(opening: 0x2f9bfd), .init(opening: 0x0c3fe0)], seconds: 1
            ) { canvas in
                var keys = [362.0, 268, 171, 80].map { CGRect(x: $0, y: 152, width: 70, height: 63) }
                keys += [398.0, 315, 229, 145, 59].map { CGRect(x: $0, y: 235, width: 63, height: 62) }
                keys.append(CGRect(x: 125, y: 316, width: 264, height: 74))
                for (index, key) in keys.enumerated() {
                    let late = Double(index) * 0.045
                    canvas.fill(
                        .box(key.minX, key.minY, key.width, key.height, 15),
                        .gradient(
                            [.white, .init(opening: 0xc3d3fb)], from: key.origin,
                            to: .init(x: key.minX, y: key.maxY))
                    ) { t in
                        let p = openingSpring(openingPart(t, late, late + 0.3))
                        return .at(y: -260 * (1 - p), opacity: min(1, p * 3))
                    }
                }
            }
        }
    }

    extension AppDelegate {
        @objc(application:configurationForConnectingSceneSession:options:)
        func application(
            _ application: UIApplication, configurationForConnecting session: UISceneSession,
            options: UIScene.ConnectionOptions
        ) -> UISceneConfiguration {
            AppOpening.shared.connect(session, options)
        }
    }
#endif
