import Foundation
import InglenookCore

// The family's shared photos for any feature that shows a few (`SharedPhotoSource`, in the core, says what may be done with
// one). Nil while photos from the home are off, on a child's phone, or with no home linked, so a feature that uses them has
// to work without.
extension AppModel {
    var sharedPhotos: (any SharedPhotoSource)? { photosAtHomeOn ? HomeSharedPhotos(model: self) : nil }
}
