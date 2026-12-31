import SwiftUI
import WidgetKit

@main
struct PortugalTowersWidgets: WidgetBundle {
    var body: some Widget {
        if #available(iOS 27, *) {
            return WidgetBundleBuilder.buildBlock(SpeedWidget(), TowersWidget(), NearbyWidget(), SpeedActivityWidget(), CarModeLiveActivity(), NetworkWatchLiveActivity())
        } else {
            return WidgetBundleBuilder.buildBlock(QuickSpeedWidget(), TowersWidget(), NearbyWidget(), SpeedActivityWidget(), CarModeLiveActivity(), NetworkWatchLiveActivity())
        }
    }
}
