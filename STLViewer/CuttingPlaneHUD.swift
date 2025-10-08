import SwiftUI

struct CuttingPlaneHUD: View {
    @ObservedObject var viewModel: STLViewerViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Cutting Planes")
                    .font(.headline)
                Spacer()
                Button {
                    viewModel.addCuttingPlane()
                } label: {
                    Image(systemName: "plus")
                        .font(.headline)
                }
                .disabled(!viewModel.canAddCuttingPlane)
                .buttonStyle(.plain)
            }

            if viewModel.cuttingPlanes.isEmpty {
                Text("Add planes to slice the model.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(viewModel.cuttingPlanes) { plane in
                    HStack(spacing: 10) {
                        Circle()
                            .fill(Color(plane.color))
                            .frame(width: 12, height: 12)
                        Toggle(plane.name, isOn: Binding(
                            get: { plane.isEnabled },
                            set: { viewModel.setCuttingPlane(plane.id, enabled: $0) }
                        ))
                        .toggleStyle(.switch)

                        Button {
                            viewModel.removeCuttingPlane(plane.id)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        viewModel.selectCuttingPlane(plane.id)
                    }
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(viewModel.selectedCuttingPlaneID == plane.id ? Color.white.opacity(0.1) : Color.clear)
                    )
                }
            }
        }
        .padding(16)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .shadow(radius: 6)
    }
}
