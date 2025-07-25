// Create a new parent view to display ContentView and ControlPanel side by side
import SwiftUI

struct MainPanelView: View {
    @ObservedObject var viewModel: STLViewerViewModel
    
    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            ContentView()
                .frame(minWidth: 300, maxWidth: 400)
            Divider()
                .frame(maxHeight: .infinity)
            ControlPanel(viewModel: viewModel)
                .frame(minWidth: 350, maxWidth: 450)
        }
        .padding()
        .frame(minHeight: 500)
        .glassBackgroundEffect()
    }
}
