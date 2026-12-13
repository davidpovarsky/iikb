import Testing
import UIKit

@testable import FullKeyboard

@MainActor
struct PhotoGridTests {
    @Test func chatGridHasDirectDragWithoutChangingAttachmentSelection() throws {
        let photos = ChatPhotos()
        let grid = photos.grid
        let collection = try #require(grid.subviews.compactMap { $0 as? UICollectionView }.first)
        #expect(!grid.mediaShelfStyle)
        #expect(grid.onDrag != nil)
        #expect(collection.dragInteractionEnabled)
        #expect(!grid.canDragContent())
        #expect(photos.attached.isEmpty)
        #expect(grid.picked().isEmpty)
        photos.canDragContent = { true }
        #expect(grid.canDragContent())
        #expect(photos.attached.isEmpty)
        #expect(grid.picked().isEmpty)
        photos.dropGrid()
        #expect(!grid.canDragContent())
        #expect(photos.attached.isEmpty)
    }

    @Test func dragRequiresLiveHostPermissionAndVisibleGridForBothStyles() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let controller = UIViewController()
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }
        let parent = UIView(frame: controller.view.bounds)
        controller.view.addSubview(parent)
        for mediaStyle in [false, true] {
            let grid = PhotoGrid(frame: CGRect(x: 0, y: 0, width: 390, height: 220))
            grid.mediaShelfStyle = mediaStyle
            parent.addSubview(grid)
            #expect(!grid.allowsContentDrag)
            grid.canDragContent = { true }
            #expect(grid.allowsContentDrag)
            parent.isHidden = true
            #expect(!grid.allowsContentDrag)
            parent.isHidden = false
            grid.alpha = 0
            #expect(!grid.allowsContentDrag)
            grid.alpha = 1
            #expect(grid.allowsContentDrag)
            grid.canDragContent = { false }
            #expect(!grid.allowsContentDrag)
            grid.canDragContent = { true }
            grid.removeFromSuperview()
            #expect(!grid.allowsContentDrag)
        }
    }
}
