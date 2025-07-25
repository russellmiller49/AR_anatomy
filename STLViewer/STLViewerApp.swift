import SwiftUI

@main
struct STLViewerApp: App {
    /// A single instance of the view model is shared between the immersive
    /// content and the control panel.  Using a shared `@StateObject` here
    /// ensures the model persists for the lifetime of the app and is updated
    /// consistently across multiple scenes.
    @StateObject private var viewModel = STLViewerViewModel()

    var body: some Scene {
        // Primary volumetric window hosting the file picker and control panel side by side
        WindowGroup {
            MainPanelView(viewModel: viewModel)
        }
        .windowStyle(.volumetric)
        .defaultSize(width: 1.0, height: 1.0, depth: 1.0, in: .meters)

        // Immersive space for displaying the anatomy model.  Pass the shared
        // view model into the immersive view so that it can be manipulated by
        // the control panel.
        ImmersiveSpace(id: "ImmersiveSpace") {
            ImmersiveView(viewModel: viewModel)
        }

//        // A separate volumetric window that presents the control panel.  This
//        // window can be repositioned by the user within the environment.  It
//        // shares the same view model as the immersive view so changes to
//        // visibility, scale and rotation update the model in real time.
//        WindowGroup(id: "ControlPanel") {
//            ControlPanel(viewModel: viewModel)
//                .frame(width: 450)
//                .glassBackgroundEffect()
//        }
//        .windowStyle(.volumetric)
//        .defaultSize(width: 0.5, height: 0.4, depth: 0.02, in: .meters)
    }
}
