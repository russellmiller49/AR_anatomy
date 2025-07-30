# Bundled Models

This directory contains USDZ models that are bundled with the app.

## Current Models:
1. **Y-stent_patient.usdz** - Y-shaped stent patient model
2. **Lymph_node_anatomy.usdz** - Detailed lymph node anatomy

## Adding New Models:
1. Place your .usdz file in this directory
2. Add an entry to `STLViewerViewModel.bundledModels` array
3. Make sure the file is included in your Xcode project's "Copy Bundle Resources" build phase

## Note:
These models are loaded directly from the app bundle, which is more reliable for large files than loading from external sources.