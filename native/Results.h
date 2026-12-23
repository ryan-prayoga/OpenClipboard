#import "Native.h"

typedef NS_ENUM(NSUInteger, OCResultAction) {
    OCResultSelect,
    OCResultConfirm,
    OCResultExtendSelection,
    OCResultToggleSelection,
};

// Marks drags that started in the results, so collection tabs accept only those.
extern NSPasteboardType const OCClipDragType;

@interface OCResults : NSView
+ (CGFloat)cardViewportHeight;
+ (CGFloat)compactViewportHeightWithin:(CGFloat)available;
@property(nonatomic) BOOL horizontal;
@property(nonatomic) BOOL actionsSuspended;
@property(nonatomic) BOOL preparingDrag;
@property(nonatomic, copy) NSArray<NSDictionary *> *rows;
@property(nonatomic, strong) NSMutableDictionary<NSNumber *, NSImage *> *images;
// Collection id -> @{@"color": NSColor, @"name": NSString}; marks clips that already live in a collection.
@property(nonatomic, copy) NSDictionary<NSNumber *, NSDictionary *> *collectionInfo;
@property(nonatomic) NSInteger selected;
@property(nonatomic, copy, readonly) NSIndexSet *selectedIndexes;
@property(nonatomic, copy, readonly) NSArray<NSNumber *> *draggedIDs; // set while a drag is in progress
- (void)showEmptyTitle:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol announce:(BOOL)announce;
@property(nonatomic, copy) void (^picked)(NSInteger index, OCResultAction action);
@property(nonatomic, copy) NSMenu *(^contextMenu)(NSInteger index);
@property(nonatomic, copy) void (^prepareDrag)(NSArray<NSDictionary *> *rows);
- (void)beginPreparedDrag:(NSArray<NSPasteboardItem *> *)items;
- (BOOL)hasPointerGesture;
- (NSRect)rowFrame:(NSInteger)index;
- (void)scrollRowToVisible:(NSInteger)index;
- (void)layoutRows;
- (void)scrollBy:(CGFloat)distance;   // one wheel step along the scroll axis
- (void)finishScrolling;               // jump to where an animated scroll is heading
// Settles the rows at once, with a row's corner at `offset` from the visible corner.
- (void)holdRow:(NSInteger)index at:(NSPoint)offset;
- (void)invalidateClip:(NSNumber *)identifier;
- (void)extendSelectionTo:(NSInteger)index;
- (void)toggleSelectionAt:(NSInteger)index;
- (void)replaceRowsPreservingSelection:(NSArray<NSDictionary *> *)rows;
- (NSArray<NSDictionary *> *)visibleRows;
- (BOOL)containsPickerClick:(NSEvent *)event;
@end
