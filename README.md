# STLViewer - 3D Medical Model Viewer for visionOS

A powerful 3D medical model viewer built for Apple's visionOS platform, featuring advanced cutting plane functionality, multi-format file support, and immersive anatomical visualization.

## 🌟 Features

### **Core Functionality**
- **Multi-Format Support**: Load USDZ, OBJ, and PLY files
- **Segment-Based Loading**: Load individual anatomical segments from folders
- **Immersive 3D Visualization**: Full visionOS spatial computing experience
- **Interactive Controls**: Rotate, scale, and manipulate 3D models with gestures

### **Advanced Cutting Plane System**
- **Medical Imaging Orientations**: Axial, Sagittal, and Coronal planes
- **Real-time Slicing**: GPU-accelerated mesh slicing with Metal shaders
- **Edge Highlighting**: Cut edges are highlighted for better visibility
- **Smart Bounds**: Automatic slider ranges based on model dimensions
- **Toggle Control**: Enable/disable cutting plane without losing position

### **Anatomical Segmentation**
- **Automatic Categorization**: Organs, Blood Vessels, Respiratory, Lymphatic, Other
- **Individual Visibility Control**: Show/hide specific anatomical structures
- **Color-Coded Segments**: Automatic color assignment based on anatomical type
- **Bulk Operations**: Show/hide all segments with single commands

### **User Interface**
- **Dual-Panel Design**: Main panel with file picker and immersive 3D view
- **Settings Panel**: Comprehensive controls for model manipulation
- **Responsive Controls**: Real-time updates across all UI components
- **Glass Background Effects**: Modern visionOS UI design

## 📋 Requirements

- **Platform**: visionOS 1.0+
- **Device**: Apple Vision Pro
- **Xcode**: 15.0+ with visionOS SDK
- **Swift**: 5.9+
- **RealityKit**: Latest version

## 🚀 Installation

1. **Clone the repository**
   ```bash
   git clone <repository-url>
   cd STLViewer
   ```

2. **Open in Xcode**
   ```bash
   open STLViewer.xcodeproj
   ```

3. **Build and Run**
   - Select your Apple Vision Pro as the target device
   - Press `Cmd+R` to build and run

## 📁 Project Structure

```
STLViewer/
├── STLViewer/
│   ├── STLViewerApp.swift          # Main app entry point
│   ├── STLViewerViewModel.swift    # Core view model and business logic
│   ├── ContentView.swift           # Main UI layout
│   ├── ImmersiveView.swift         # 3D immersive space
│   ├── ControlPanel.swift          # Settings and controls UI
│   ├── SegmentLoader.swift         # OBJ/PLY file loading
│   ├── MeshSlicer.swift            # Cutting plane implementation
│   ├── CuttingPlaneShader.metal    # Metal shader for cutting
│   └── UniversalCuttingPlane.mtlx  # Material definition
├── Packages/
│   └── RealityKitContent/          # Reality Composer Pro content
└── STLViewer.xcodeproj/            # Xcode project
```

## 🎮 Usage Guide

### **Loading Models**

#### **Single File (USDZ)**
1. Launch the app
2. Use the file picker to select a USDZ file
3. The model loads with automatic anatomical categorization

#### **Segment Folder (OBJ/PLY)**
1. Select "Load Segments" option
2. Choose a folder containing OBJ/PLY files
3. Each file becomes a separate segment with individual controls

### **Cutting Plane Controls**

#### **Enable Cutting Plane**
1. Go to **Settings** tab in the control panel
2. Toggle **"Cutting Plane"** ON
3. Choose orientation: Axial, Sagittal, or Coronal

#### **Adjust Position**
- Use the position slider to move the cutting plane through the model
- See real-time cross-sections of all anatomical structures
- Cut edges are highlighted in white for better visibility

### **Model Manipulation**

#### **Rotation**
- Use the rotation sliders (X, Y, Z) in Settings
- Values are in degrees for easy adjustment
- Updates apply in real-time

#### **Scaling**
- Adjust the model scale slider
- Default scale is 1.0 (native size)
- Supports fine-grained control

#### **Visibility**
- Toggle individual segments on/off
- Use "Show All" or "Hide All" for bulk operations
- Segments are categorized by anatomical type

## 🔧 Technical Details

### **Supported File Formats**

#### **USDZ Files**
- Native Apple format with full RealityKit support
- Automatic material and texture preservation
- Hierarchical structure support

#### **OBJ Files**
- Vertex positions, normals, and faces
- MTL material file support for colors
- Automatic mesh generation

#### **PLY Files**
- ASCII and binary format support
- Vertex colors and normals
- Efficient mesh representation

### **Cutting Plane Implementation**

#### **GPU Acceleration**
- Metal shader-based cutting plane
- Real-time triangle splitting and capping
- Smooth edge rendering with epsilon smoothing

#### **Medical Orientations**
- **Axial**: Horizontal cuts (Y-axis) - like CT axial slices
- **Sagittal**: Left/right cuts (X-axis) - side view
- **Coronal**: Front/back cuts (Z-axis) - frontal view

### **Performance Optimizations**
- Efficient mesh processing with RealityKit
- GPU-accelerated rendering
- Smart bounds calculation
- Original material preservation and restoration

## 🎯 Medical Applications

### **Perfect for:**
- **Medical Education**: Interactive 3D anatomy exploration
- **Surgical Planning**: Pre-operative model analysis
- **Patient Communication**: Visual explanation of procedures
- **Research**: 3D anatomical data visualization

### **Supported Anatomical Structures**
- **Heart** (red)
- **Lungs** (pink)
- **Arteries/Aorta** (red)
- **Veins** (blue)
- **Airway/Trachea** (cyan)
- **Esophagus** (orange)
- **Lymph Nodes** (green)
- **Thyroid** (purple)
- **Other structures** (gray)

## 🔄 Development

### **Adding New Features**
1. Modify `STLViewerViewModel.swift` for core logic
2. Update `ControlPanel.swift` for UI controls
3. Add Metal shaders in `CuttingPlaneShader.metal`
4. Test with various model formats

### **File Format Support**
- Extend `SegmentLoader.swift` for new formats
- Add parsing logic for vertex data
- Implement material/color support

### **UI Customization**
- Modify `ContentView.swift` for layout changes
- Update `ControlPanel.swift` for new controls
- Customize `ImmersiveView.swift` for 3D interactions

## 📝 License

This project is licensed under the MIT License - see the LICENSE file for details.

## 🤝 Contributing

1. Fork the repository
2. Create a feature branch (`git checkout -b feature/amazing-feature`)
3. Commit your changes (`git commit -m 'Add amazing feature'`)
4. Push to the branch (`git push origin feature/amazing-feature`)
5. Open a Pull Request

## 📞 Support

For questions, issues, or feature requests:
- Create an issue in the repository
- Check the `INTEGRATION_GUIDE.md` for detailed setup instructions
- Review the code comments for implementation details

## 🔮 Future Enhancements

- **Volume Rendering**: Support for medical imaging data
- **Annotation Tools**: Add measurement and annotation capabilities
- **Export Features**: Save cutting plane views and measurements
- **Collaboration**: Multi-user viewing and annotation
- **AI Integration**: Automatic anatomical structure detection

---

**Built with ❤️ for the medical visualization community** 