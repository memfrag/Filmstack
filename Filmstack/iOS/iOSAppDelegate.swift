//
//  Copyright © 2026 Apparata AB. All rights reserved.
//

#if os(iOS)

import SwiftUI

class iOSAppDelegate: NSObject, UIApplicationDelegate {
    
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        return true
    }

    // Supported orientations come from the Info.plist keys
    // (UISupportedInterfaceOrientations and its ~ipad variant). An override
    // here locked every iPhone, including the iPhone Duo's inner screen, to
    // portrait.
}

#endif
