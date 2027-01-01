#import <AppKit/AppKit.h>
#import <ServiceManagement/ServiceManagement.h>
#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <sys/socket.h>
#import <sys/un.h>

typedef NSDictionary<NSString *, id> Answer;

static const CGFloat farAway = -20000;
static const NSTimeInterval patience = 20;

static NSPoint pointer = {-1, -1};
static NSUInteger pressedButtons;
static NSArray<NSDictionary *> *seen;
static NSMenu *shownMenu;
static BOOL isServingMenu;
static NSPasteboard *clipboard;
static NSPasteboard *carried;
static id dragSource;
static NSDraggingSession *dragSession;
static NSURL *chosenFile;
static void (^filePanelAnswer)(NSModalResponse);

static Answer *done(id result) {
    return @{@"ok" : @YES, @"result" : result ?: NSNull.null};
}

static Answer *refused(NSString *why) {
    return @{@"ok" : @NO, @"why" : why ?: @"no reason given"};
}

static Answer *onMain(Answer * (^work)(void)) {
    __block Answer *answer;
    dispatch_semaphore_t finished = dispatch_semaphore_create(0);
    CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopCommonModes, ^{
        @try {
            answer = work();
        } @catch (NSException *problem) {
            answer = refused(problem.description);
        }
        dispatch_semaphore_signal(finished);
    });
    CFRunLoopWakeUp(CFRunLoopGetMain());
    if (dispatch_semaphore_wait(finished, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(patience * NSEC_PER_SEC)))) {
        return refused(@"the app did not answer in 20 s");
    }
    return answer;
}

static IMP replace(Class class, SEL selector, id block) {
    Method method = class_getInstanceMethod(class, selector);
    return method ? method_setImplementation(method, imp_implementationWithBlock(block)) : NULL;
}

static void serveMenu(void (^work)(void)) {
    BOOL wasServing = isServingMenu;
    isServingMenu = YES;
    work();
    isServingMenu = wasServing;
}

static void refresh(NSMenu *menu) {
    if ([menu.delegate respondsToSelector:@selector(menuNeedsUpdate:)]) [menu.delegate menuNeedsUpdate:menu];
    [menu update];
}

static void tellOutside(NSString *what) {
    FILE *log = fopen(getenv("KALICAT_VERIFY_OUTSIDE"), "a");
    if (log) {
        fprintf(log, "%s\n", what.UTF8String);
        fclose(log);
    }
}

static NSWindow *mainWindow(void) {
    for (NSWindow *window in NSApp.windows) {
        if ([window.identifier isEqualToString:@"main"]) return window;
    }
    return nil;
}

static NSArray<NSWindow *> *windowsFrontToBack(void) {
    NSMutableArray *windows = [NSMutableArray array];
    for (NSWindow *window = mainWindow(); window; window = window.attachedSheet)
        [windows insertObject:window atIndex:0];
    if (NSApp.modalWindow && ![windows containsObject:NSApp.modalWindow])
        [windows insertObject:NSApp.modalWindow atIndex:0];
    return windows;
}

static NSWindow *frontWindow(void) {
    return windowsFrontToBack().firstObject;
}

static NSWindow *giveKeyboardToFrontWindow(void) {
    static __weak NSWindow *holder;
    NSWindow *front = frontWindow();
    if (front && front != holder) {
        [holder resignKeyWindow];
        [front becomeKeyWindow];
        holder = front;
    }
    return front;
}

static void sendAway(NSWindow *window) {
    if (window.frame.origin.x > farAway / 2) [window setFrameOrigin:NSMakePoint(farAway, farAway)];
}

static NSPoint fromTop(NSWindow *window, double x, double y) {
    return NSMakePoint(x, window.frame.size.height - y);
}

static id ask(id element, SEL question) {
    if (![element respondsToSelector:question]) return nil;
    if (strcmp([element methodSignatureForSelector:question].methodReturnType, "@") != 0) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(element, question);
}

static NSString *text(id value) {
    if ([value isKindOfClass:NSAttributedString.class]) return [value string];
    return value && value != NSNull.null ? [value description] : @"";
}

static BOOL hasKeyboard(id element, NSRect frame, NSWindow *window) {
    if ([element respondsToSelector:@selector(isAccessibilityFocused)] && [element isAccessibilityFocused]) return YES;
    NSResponder *holder = window.firstResponder;
    if (![holder isKindOfClass:NSTextView.class] || ![(NSTextView *)holder isEditable]) return NO;
    NSRect typing = [window convertRectToScreen:[(NSView *)holder convertRect:[(NSView *)holder visibleRect]
                                                                       toView:nil]];
    return NSPointInRect(NSMakePoint(NSMidX(typing), NSMidY(typing)), frame);
}

static void look(id element, NSInteger depth, NSWindow *window, NSRect inSight, NSMutableArray *found) {
    if (depth > 60 || found.count > 5000) return;
    NSRect frame =
        [element respondsToSelector:@selector(accessibilityFrame)] ? [element accessibilityFrame] : NSZeroRect;
    if (!isfinite(NSMaxX(frame)) || !isfinite(NSMaxY(frame))) frame = NSZeroRect;
    NSString *role = text(ask(element, @selector(accessibilityRole)));
    if (role.length) {
        BOOL isEnabled =
            [element isKindOfClass:NSTextView.class]
                ? [element isEditable]
                : ![element respondsToSelector:@selector(isAccessibilityEnabled)] || [element isAccessibilityEnabled];
        BOOL isTyped = [@[ NSAccessibilityTextFieldRole, NSAccessibilityTextAreaRole ] containsObject:role];
        BOOL isSelected =
            [element respondsToSelector:@selector(isAccessibilitySelected)] && [element isAccessibilitySelected];
        NSMutableArray *actions = [NSMutableArray array];
        for (NSAccessibilityCustomAction *action in ask(element, @selector(accessibilityCustomActions))) {
            [actions addObject:text(action.name)];
        }
        [found addObject:@{
            @"element" : element,
            @"depth" : @(depth),
            @"role" : role,
            @"subrole" : text(ask(element, @selector(accessibilitySubrole))),
            @"label" : text(ask(element, @selector(accessibilityLabel))),
            @"title" : text(ask(element, @selector(accessibilityTitle))),
            @"value" : text(ask(element, @selector(accessibilityValue))),
            @"prompt" : text(ask(element, @selector(accessibilityPlaceholderValue))),
            @"x" : @(round(NSMinX(frame) - NSMinX(window.frame))),
            @"y" : @(round(NSMaxY(window.frame) - NSMaxY(frame))),
            @"w" : @(round(NSWidth(frame))),
            @"h" : @(round(NSHeight(frame))),
            @"enabled" : @(isEnabled),
            @"focused" : @(isTyped && hasKeyboard(element, frame, window)),
            @"selected" : @(isSelected),
            @"in_sight" : @(NSPointInRect(NSMakePoint(NSMidX(frame), NSMidY(frame)), inSight)),
            @"actions" : actions,
        }];
    }
    if ([role isEqualToString:NSAccessibilityScrollAreaRole]) inSight = NSIntersectionRect(inSight, frame);
    for (id child in ask(element, @selector(accessibilityChildren))) look(child, depth + 1, window, inSight, found);
}

static Answer *readTree(void) {
    NSWindow *window = frontWindow();
    if (!window) return refused(@"the app has no window");
    NSMutableArray *found = [NSMutableArray array];
    look(window, 0, window, window.frame, found);
    seen = found;
    NSMutableArray *plain = [NSMutableArray array];
    for (NSDictionary *element in found) {
        NSMutableDictionary *copy = [element mutableCopy];
        [copy removeObjectForKey:@"element"];
        [plain addObject:copy];
    }
    return done(plain);
}

static NSArray<NSView *> *viewsOf(NSWindow *window) {
    NSMutableArray<NSView *> *views = [NSMutableArray array];
    if (window.contentView.superview) [views addObject:window.contentView.superview];
    for (NSUInteger next = 0; next < views.count; next++) [views addObjectsFromArray:views[next].subviews];
    return views;
}

static void moveSight(NSScrollView *scroll, NSPoint origin) {
    NSRect sight = scroll.contentView.bounds;
    sight.origin = origin;
    [scroll.contentView scrollToPoint:[scroll.contentView constrainBoundsRect:sight].origin];
    [scroll reflectScrolledClipView:scroll.contentView];
}

static Answer *reveal(NSDictionary *element) {
    NSWindow *window = frontWindow();
    NSPoint center = fromTop(window, [element[@"x"] doubleValue] + [element[@"w"] doubleValue] / 2,
                             [element[@"y"] doubleValue] + [element[@"h"] doubleValue] / 2);
    for (NSView *view in viewsOf(window)) {
        if (![view isKindOfClass:NSScrollView.class] || view.isHiddenOrHasHiddenAncestor) continue;
        NSScrollView *scroll = (NSScrollView *)view;
        NSView *page = scroll.documentView;
        NSPoint place = [page convertPoint:center fromView:nil];
        NSRect sight = scroll.contentView.bounds;
        NSEdgeInsets covered = scroll.contentView.contentInsets;
        NSRect clear =
            NSMakeRect(NSMinX(sight) + covered.left, NSMinY(sight) + covered.top,
                       NSWidth(sight) - covered.left - covered.right, NSHeight(sight) - covered.top - covered.bottom);
        if (!page || !NSPointInRect(place, page.bounds) || NSPointInRect(place, clear)) continue;
        moveSight(scroll, NSMakePoint(place.x - covered.left - NSWidth(clear) / 2,
                                      place.y - covered.top - NSHeight(clear) / 2));
        center = [page convertPoint:place toView:nil];
    }
    return done(nil);
}

static Answer *scroll(NSPoint place, double across, double down) {
    NSScrollView *target;
    for (NSView *view in viewsOf(frontWindow())) {
        if (![view isKindOfClass:NSScrollView.class] || view.isHiddenOrHasHiddenAncestor) continue;
        if (!NSPointInRect(place, [view convertRect:view.bounds toView:nil])) continue;
        NSScrollView *scroll = (NSScrollView *)view;
        NSSize page = scroll.documentView.frame.size, sight = scroll.contentView.bounds.size;
        if ((down != 0 && page.height > sight.height + 1) || (across != 0 && page.width > sight.width + 1))
            target = scroll;
    }
    if (!target) return refused(@"nothing scrolls that way there");
    double way = target.documentView.isFlipped ? 1 : -1;
    NSPoint before = target.contentView.bounds.origin;
    moveSight(target, NSMakePoint(before.x + across, before.y + way * down));
    NSPoint after = target.contentView.bounds.origin;
    return done(
        [NSString stringWithFormat:@"moved %.0f across, %.0f down", after.x - before.x, way * (after.y - before.y)]);
}

static NSEvent *mouse(NSEventType type, NSPoint place, NSWindow *window, NSInteger count, NSEventModifierFlags flags) {
    static NSInteger number = 1000;
    BOOL isPressing =
        type != NSEventTypeMouseMoved && type != NSEventTypeLeftMouseUp && type != NSEventTypeRightMouseUp;
    return [NSEvent mouseEventWithType:type
                              location:place
                         modifierFlags:flags
                             timestamp:NSProcessInfo.processInfo.systemUptime
                          windowNumber:window.windowNumber
                               context:nil
                           eventNumber:++number
                            clickCount:count
                              pressure:isPressing];
}

static void post(NSEvent *event, NSTimeInterval pause) {
    [NSApp postEvent:event atStart:NO];
    [NSThread sleepForTimeInterval:pause];
}

static NSTimeInterval lastPresses[8];

static void waitPastTheLostClick(void) {
    NSTimeInterval wait;
    do {
        wait = 0;
        for (int i = 0; i < 8; i++) {
            NSTimeInterval age = NSProcessInfo.processInfo.systemUptime - lastPresses[i];
            if (age > 1.75 && age < 2.25) wait = MAX(wait, 2.26 - age);
        }
        [NSThread sleepForTimeInterval:wait];
    } while (wait > 0);
}

static void rememberPress(void) {
    static int next;
    lastPresses[next++ % 8] = NSProcessInfo.processInfo.systemUptime;
}

static Answer *press(NSWindow *window, NSPoint place, NSInteger count, NSEventModifierFlags flags, BOOL isRight) {
    if (shownMenu) return refused(@"a context menu is open: pick one of its items, or press esc");
    waitPastTheLostClick();
    pointer = place;
    post(mouse(NSEventTypeMouseMoved, place, window, 0, flags), 0.015);
    for (NSInteger click = 1; click <= count; click++) {
        pressedButtons = isRight ? 2 : 1;
        post(mouse(isRight ? NSEventTypeRightMouseDown : NSEventTypeLeftMouseDown, place, window, click, flags), 0.06);
        pressedButtons = 0;
        post(mouse(isRight ? NSEventTypeRightMouseUp : NSEventTypeLeftMouseUp, place, window, click, flags),
             click < count ? 0.09 : 0.03);
    }
    rememberPress();
    return onMain(^{
        return done([shownMenu.itemArray valueForKey:@"title"]);
    });
}

@interface Drop : NSObject <NSDraggingInfo>
@property NSPoint place;
@property NSWindow *window;
@end

@implementation Drop
@synthesize draggingFormation, animatesToDestination, numberOfValidItemsForDrop;

- (NSWindow *)draggingDestinationWindow {
    return self.window;
}

- (NSDragOperation)draggingSourceOperationMask {
    return NSDragOperationCopy | NSDragOperationMove;
}

- (NSPoint)draggingLocation {
    return self.place;
}

- (NSPoint)draggedImageLocation {
    return self.place;
}

- (NSImage *)draggedImage {
    return nil;
}

- (NSPasteboard *)draggingPasteboard {
    return carried;
}

- (id)draggingSource {
    return nil;
}

- (NSInteger)draggingSequenceNumber {
    return (NSInteger)(__bridge void *)self;
}

- (NSSpringLoadingHighlight)springLoadingHighlight {
    return NSSpringLoadingHighlightNone;
}

- (void)slideDraggedImageTo:(NSPoint)place {
}

- (void)resetSpringLoading {
}

- (void)enumerateDraggingItemsWithOptions:(NSDraggingItemEnumerationOptions)options
                                  forView:(NSView *)view
                                  classes:(NSArray<Class> *)classes
                            searchOptions:(NSDictionary *)searchOptions
                               usingBlock:(void (^)(NSDraggingItem *, NSInteger, BOOL *))block {
    BOOL stop = NO;
    for (NSUInteger i = 0; i < carried.pasteboardItems.count && !stop; i++) {
        block([[NSDraggingItem alloc] initWithPasteboardWriter:@"card"], (NSInteger)i, &stop);
    }
}
@end

static NSDraggingSession *beginDragging(NSArray<NSDraggingItem *> *items, id source) {
    carried = [NSPasteboard pasteboardWithUniqueName];
    [carried writeObjects:[items valueForKey:@"item"]];
    dragSource = source;
    dragSession = [NSDraggingSession new];
    if ([source respondsToSelector:@selector(draggingSession:willBeginAtPoint:)]) {
        [source draggingSession:dragSession willBeginAtPoint:NSZeroPoint];
    }
    return dragSession;
}

static Answer *drop(NSWindow *window, NSPoint place) {
    NSView *target;
    for (NSView *view in viewsOf(window)) {
        if (!view.registeredDraggedTypes.count || view.isHiddenOrHasHiddenAncestor) continue;
        if (NSPointInRect(place, [view convertRect:view.bounds toView:nil])) target = view;
    }
    Drop *drop = [Drop new];
    drop.place = place;
    drop.window = window;
    [target draggingEntered:drop];
    NSDragOperation operation = [target draggingUpdated:drop];
    BOOL isTaken =
        operation != NSDragOperationNone && [target prepareForDragOperation:drop] && [target performDragOperation:drop];
    if (isTaken) {
        [target concludeDragOperation:drop];
    } else {
        [target draggingExited:drop];
    }
    if ([dragSource respondsToSelector:@selector(draggingSession:endedAtPoint:operation:)]) {
        [dragSource draggingSession:dragSession
                       endedAtPoint:NSZeroPoint
                          operation:isTaken ? operation : NSDragOperationNone];
    }
    [carried releaseGlobally];
    dragSource = nil;
    dragSession = nil;
    return isTaken ? done(@"dropped") : refused(@"nothing takes what is dragged there");
}

static Answer *drag(NSWindow *window, NSPoint from, NSPoint to) {
    static const NSInteger steps = 14;
    waitPastTheLostClick();
    pointer = from;
    post(mouse(NSEventTypeMouseMoved, from, window, 0, 0), 0.015);
    pressedButtons = 1;
    post(mouse(NSEventTypeLeftMouseDown, from, window, 1, 0), 0.06);
    for (NSInteger step = 1; step <= steps && !dragSession; step++) {
        double part = (double)step / steps;
        pointer = NSMakePoint(from.x + (to.x - from.x) * part, from.y + (to.y - from.y) * part);
        post(mouse(NSEventTypeLeftMouseDragged, pointer, window, 1, 0), 0.03);
    }
    pointer = to;
    pressedButtons = 0;
    Answer *answer = dragSession ? onMain(^{
        return drop(window, to);
    })
                                 : done(@"dragged");
    post(mouse(NSEventTypeLeftMouseUp, to, window, 1, 0), 0.03);
    rememberPress();
    return answer;
}

static Answer *pressKey(NSWindow *window, NSString *characters, unsigned short code, NSEventModifierFlags flags) {
    for (NSNumber *type in @[ @(NSEventTypeKeyDown), @(NSEventTypeKeyUp) ]) {
        post([NSEvent keyEventWithType:type.unsignedIntegerValue
                                    location:NSZeroPoint
                               modifierFlags:flags
                                   timestamp:NSProcessInfo.processInfo.systemUptime
                                windowNumber:window.windowNumber
                                     context:nil
                                  characters:characters
                 charactersIgnoringModifiers:characters
                                   isARepeat:NO
                                     keyCode:code],
             0.03);
    }
    return done(nil);
}

static Answer *type(NSString *words) {
    id field = frontWindow().firstResponder;
    if (![field respondsToSelector:@selector(insertText:replacementRange:)]) {
        return refused([NSString stringWithFormat:@"no text field has the keyboard, %@ has it", [field className]]);
    }
    [(id<NSTextInputClient>)field insertText:words replacementRange:NSMakeRange(NSNotFound, 0)];
    return done(nil);
}

static Answer *choose(NSMenu *menu, NSArray<NSString *> *path) {
    NSMenuItem *item;
    for (NSString *title in path) {
        serveMenu(^{
            refresh(menu);
        });
        item = nil;
        for (NSMenuItem *candidate in menu.itemArray) {
            if ([candidate.title isEqualToString:title] || [candidate.submenu.title isEqualToString:title])
                item = candidate;
        }
        if (!item)
            return refused(
                [NSString stringWithFormat:@"no item %@ among %@", title,
                                           [[menu.itemArray valueForKey:@"title"] componentsJoinedByString:@", "]]);
        menu = item.submenu;
    }
    if (!item.isEnabled) return refused([item.title stringByAppendingString:@" is off"]);
    [shownMenu cancelTracking];
    CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopDefaultMode, ^{
        serveMenu(^{
            [item.menu performActionForItemAtIndex:[item.menu indexOfItem:item]];
        });
    });
    return done(nil);
}

static Answer *act(NSDictionary *element, NSString *name) {
    for (NSAccessibilityCustomAction *action in ask(element[@"element"], @selector(accessibilityCustomActions))) {
        if (![action.name isEqualToString:name]) continue;
        BOOL isDone = action.handler ? action.handler()
                                     : ((BOOL (*)(id, SEL, id))objc_msgSend)(action.target, action.selector, action);
        return isDone ? done(nil) : refused(@"the action answered that it did nothing");
    }
    return refused([@"no action " stringByAppendingString:name]);
}

static void holdFilePanel(id panel, void (^finish)(NSModalResponse)) {
    filePanelAnswer = finish;
    for (NSString *question in @[ @"URLs", @"_securityScopedURLs" ]) {
        replace([panel class], NSSelectorFromString(question), ^NSArray *(id panel) {
            return chosenFile ? @[ chosenFile ] : @[];
        });
    }
}

static Answer *answerFilePanel(NSString *path) {
    if (!filePanelAnswer) return refused(@"the app is not asking for a file");
    chosenFile = path.length ? [NSURL fileURLWithPath:path] : nil;
    void (^answer)(NSModalResponse) = filePanelAnswer;
    filePanelAnswer = nil;
    answer(chosenFile ? NSModalResponseOK : NSModalResponseCancel);
    return done(nil);
}

static Answer *photograph(NSString *path) {
    typedef CGImageRef (*Photograph)(CGRect, CFArrayRef, uint32_t);
    Photograph take = (Photograph)dlsym(RTLD_DEFAULT, "CGWindowListCreateImageFromArray");
    if (!take) return refused(@"this macOS has no CGWindowListCreateImageFromArray");
    CFMutableArrayRef numbers = CFArrayCreateMutable(NULL, 0, NULL);
    for (NSWindow *window in windowsFrontToBack()) CFArrayAppendValue(numbers, (void *)(uintptr_t)window.windowNumber);
    static const uint32_t withoutShadow = 1 << 0, atOnePixelPerPoint = 1 << 4;
    CGImageRef image = take(CGRectNull, numbers, withoutShadow | atOnePixelPerPoint);
    CFRelease(numbers);
    if (!image) return refused(@"macOS gave no picture of the window");
    NSBitmapImageRep *picture = [[NSBitmapImageRep alloc] initWithCGImage:image];
    CGImageRelease(image);
    NSData *file = [picture representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    return [file writeToFile:path atomically:YES] ? done(path)
                                                  : refused([@"cannot write " stringByAppendingString:path]);
}

static Answer *resize(double width, double height) {
    [mainWindow() setFrame:NSMakeRect(farAway, farAway, width, height) display:YES];
    NSSize size = mainWindow().frame.size;
    return done([NSString stringWithFormat:@"%.0f by %.0f", size.width, size.height]);
}

static Answer *about(void) {
    NSWindow *window = mainWindow();
    return done(@{
        @"pid" : @(getpid()),
        @"home" : NSHomeDirectory(),
        @"window" : window ? NSStringFromSize(window.frame.size) : @"",
        @"is_away" : [NSNumber numberWithBool:window.frame.origin.x < farAway / 2],
    });
}

static Answer *activate(void) {
    [mainWindow() becomeMainWindow];
    [mainWindow() becomeKeyWindow];
    [NSNotificationCenter.defaultCenter postNotificationName:NSApplicationDidBecomeActiveNotification object:NSApp];
    return done(nil);
}

static Answer *answer(NSDictionary *request) {
    NSString *command = request[@"command"];
    double x = [request[@"x"] doubleValue], y = [request[@"y"] doubleValue];
    NSEventModifierFlags flags = [request[@"flags"] unsignedIntegerValue];
    NSUInteger index = [request[@"index"] unsignedIntegerValue];
    __block NSWindow *window;
    __block NSDictionary *element;
    onMain(^{
        window = giveKeyboardToFrontWindow();
        element = index < seen.count ? seen[index] : nil;
        return done(nil);
    });

    if ([command isEqualToString:@"click"]) {
        return press(window, fromTop(window, x, y), [request[@"count"] integerValue], flags,
                     [request[@"right"] boolValue]);
    }
    if ([command isEqualToString:@"drag"]) {
        return drag(window, fromTop(window, x, y),
                    fromTop(window, [request[@"to_x"] doubleValue], [request[@"to_y"] doubleValue]));
    }
    if ([command isEqualToString:@"key"]) {
        return pressKey(window, request[@"characters"], [request[@"code"] unsignedShortValue], flags);
    }
    return onMain(^{
        if ([command isEqualToString:@"about"]) return about();
        if ([command isEqualToString:@"activate"]) return activate();
        if ([command isEqualToString:@"tree"]) return readTree();
        if ([command isEqualToString:@"reveal"]) return reveal(element);
        if ([command isEqualToString:@"scroll"]) {
            return scroll(fromTop(window, x, y), [request[@"across"] doubleValue], [request[@"down"] doubleValue]);
        }
        if ([command isEqualToString:@"type"]) return type(request[@"text"]);
        if ([command isEqualToString:@"menu"]) return choose(NSApp.mainMenu, request[@"path"]);
        if ([command isEqualToString:@"context"])
            return shownMenu ? choose(shownMenu, request[@"path"]) : refused(@"no context menu is open");
        if ([command isEqualToString:@"act"]) return act(element, request[@"name"]);
        if ([command isEqualToString:@"file"]) return answerFilePanel(request[@"path"]);
        if ([command isEqualToString:@"clipboard"])
            return done([clipboard stringForType:NSPasteboardTypeString] ?: @"");
        if ([command isEqualToString:@"photo"]) return photograph(request[@"path"]);
        if ([command isEqualToString:@"size"])
            return resize([request[@"width"] doubleValue], [request[@"height"] doubleValue]);
        return refused([@"unknown command " stringByAppendingString:command ?: @""]);
    });
}

static BOOL wakeAccessibility(void) {
    AXUIElementRef app = AXUIElementCreateApplication(getpid());
    AXUIElementSetAttributeValue(app, CFSTR("AXEnhancedUserInterface"), kCFBooleanTrue);
    CFTypeRef windows = NULL;
    AXUIElementCopyAttributeValue(app, kAXWindowsAttribute, &windows);
    BOOL isAwake = NO;
    for (id window in CFBridgingRelease(windows)) {
        CFTypeRef children = NULL;
        AXUIElementCopyAttributeValue((__bridge AXUIElementRef)window, kAXChildrenAttribute, &children);
        isAwake = isAwake || children;
        if (children) CFRelease(children);
    }
    CFRelease(app);
    return isAwake;
}

static void serve(const char *path) {
    struct sockaddr_un address = {.sun_family = AF_UNIX};
    strlcpy(address.sun_path, path, sizeof address.sun_path);
    unlink(path);
    int server = socket(AF_UNIX, SOCK_STREAM, 0);
    if (bind(server, (struct sockaddr *)&address, sizeof address) || listen(server, 4)) {
        fprintf(stderr, "driver: cannot listen at %s: %s\n", path, strerror(errno));
        return;
    }
    BOOL isAwake = NO;
    for (;;) {
        int client = accept(server, NULL, NULL);
        if (client < 0) continue;
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &(int){1}, sizeof(int));
        isAwake = isAwake || wakeAccessibility();
        @autoreleasepool {
            NSMutableData *sent = [NSMutableData data];
            char piece[65536];
            for (ssize_t count; (count = read(client, piece, sizeof piece)) > 0;) {
                [sent appendBytes:piece length:(NSUInteger)count];
                if (memchr(piece, '\n', (size_t)count)) break;
            }
            NSDictionary *request = [NSJSONSerialization JSONObjectWithData:sent options:0 error:nil];
            NSData *reply = [NSJSONSerialization dataWithJSONObject:answer(request ?: @{}) options:0 error:nil];
            for (NSUInteger start = 0; start < reply.length;) {
                ssize_t count = write(client, (const char *)reply.bytes + start, reply.length - start);
                if (count <= 0) break;
                start += (NSUInteger)count;
            }
            close(client);
        }
    }
}

static void keepOffTheScreen(void) {
    static void (*order)(id, SEL, NSWindowOrderingMode, NSInteger);
    order = (void *)replace(NSWindow.class, @selector(orderWindow:relativeTo:),
                            ^(NSWindow *window, NSWindowOrderingMode mode, NSInteger other) {
                                sendAway(window);
                                order(window, @selector(orderWindow:relativeTo:), mode, other);
                            });
    replace(NSWindow.class, @selector(constrainFrameRect:toScreen:),
            ^NSRect(id window, NSRect frame, NSScreen *screen) {
                return frame;
            });
    replace(NSApplication.class, @selector(activateIgnoringOtherApps:),
            ^(id app, BOOL force){
            });
    replace(NSApplication.class, @selector(activate),
            ^(id app){
            });
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSNotificationName name in
         @[ NSWindowDidUpdateNotification, NSWindowDidMoveNotification, NSWindowDidBecomeKeyNotification ]) {
        [center addObserverForName:name
                            object:nil
                             queue:nil
                        usingBlock:^(NSNotification *note) {
                            sendAway(note.object);
                        }];
    }
    [center addObserverForName:NSApplicationWillFinishLaunchingNotification
                        object:nil
                         queue:nil
                    usingBlock:^(NSNotification *note) {
                        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
                    }];
}

static void passForTheFrontApp(void) {
    replace(NSWindow.class, @selector(occlusionState), ^NSWindowOcclusionState(id window) {
        return NSWindowOcclusionStateVisible;
    });
    replace(NSWindow.class, @selector(isKeyWindow), ^BOOL(id window) {
        return window == frontWindow();
    });
    replace(NSWindow.class, @selector(isMainWindow), ^BOOL(id window) {
        return window == mainWindow();
    });
    replace(NSApplication.class, @selector(occlusionState), ^NSApplicationOcclusionState(id app) {
        return NSApplicationOcclusionStateVisible;
    });
    replace(NSApplication.class, @selector(isActive), ^BOOL(id app) {
        return YES;
    });
    replace(NSApplication.class, @selector(mainWindow), ^NSWindow *(id app) {
        return mainWindow();
    });
    static NSWindow *(*key)(id, SEL);
    key = (void *)replace(NSApplication.class, @selector(keyWindow), ^NSWindow *(id app) {
        return isServingMenu ? frontWindow() : key(app, @selector(keyWindow));
    });
    static BOOL (*shortcut)(id, SEL, NSEvent *);
    shortcut = (void *)replace(NSMenu.class, @selector(performKeyEquivalent:), ^BOOL(id menu, NSEvent *event) {
        __block BOOL isTaken;
        serveMenu(^{
            refresh(menu);
            isTaken = shortcut(menu, @selector(performKeyEquivalent:), event);
        });
        return isTaken;
    });
    replace(object_getClass(NSEvent.class), @selector(pressedMouseButtons), ^NSUInteger(id class) {
        return pressedButtons;
    });
    static NSPoint (*place)(id, SEL);
    place = (void *)replace(NSWindow.class, @selector(mouseLocationOutsideOfEventStream), ^NSPoint(NSWindow *window) {
        return pointer.x < 0 ? place(window, @selector(mouseLocationOutsideOfEventStream)) : pointer;
    });
}

static void writeDownWhatGoesOutside(void) {
    replace(NSWorkspace.class, @selector(openURL:), ^BOOL(id workspace, NSURL *url) {
        tellOutside([@"open " stringByAppendingString:url.absoluteString]);
        return YES;
    });
    replace(NSWorkspace.class, @selector(openURL:configuration:completionHandler:),
            ^(id workspace, NSURL *url, id options, void (^finish)(id, NSError *)) {
                tellOutside([@"open " stringByAppendingString:url.absoluteString]);
                if (finish) finish(nil, nil);
            });
    replace(NSWorkspace.class, @selector(openApplicationAtURL:configuration:completionHandler:),
            ^(id workspace, NSURL *url, id options, void (^finish)(id, NSError *)) {
                tellOutside([@"open " stringByAppendingString:url.absoluteString]);
                if (finish) finish(nil, nil);
            });
    replace(NSWorkspace.class, @selector(activateFileViewerSelectingURLs:), ^(id workspace, NSArray<NSURL *> *files) {
        tellOutside([@"show in the Finder "
            stringByAppendingString:[[files valueForKey:@"path"] componentsJoinedByString:@" "]]);
    });
    replace(object_getClass(SMAppService.class), @selector(openSystemSettingsLoginItems), ^(id class) {
        tellOutside(@"open the login items in System Settings");
    });
    clipboard = [NSPasteboard pasteboardWithUniqueName];
    replace(object_getClass(NSPasteboard.class), @selector(generalPasteboard), ^NSPasteboard *(id class) {
        return clipboard;
    });
    replace(NSResponder.class, @selector(noResponderFor:),
            ^(id responder, SEL action){
            });
}

static void answerInPlaceOfMacOS(void) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserverForName:NSMenuDidBeginTrackingNotification
                        object:nil
                         queue:nil
                    usingBlock:^(NSNotification *note) {
                        shownMenu = note.object;
                    }];
    [center addObserverForName:NSMenuDidEndTrackingNotification
                        object:nil
                         queue:nil
                    usingBlock:^(NSNotification *note) {
                        shownMenu = nil;
                    }];
    replace(NSSavePanel.class, @selector(beginSheetModalForWindow:completionHandler:),
            ^(id panel, NSWindow *window, void (^finish)(NSModalResponse)) {
                holdFilePanel(panel, finish);
            });
    replace(NSSavePanel.class, @selector(beginWithCompletionHandler:), ^(id panel, void (^finish)(NSModalResponse)) {
        holdFilePanel(panel, finish);
    });
    replace(NSView.class, @selector(beginDraggingSessionWithItems:event:source:),
            ^NSDraggingSession *(id view, NSArray *items, NSEvent *event, id source) {
                return beginDragging(items, source);
            });
    replace(NSView.class, @selector(beginDraggingSessionWithItems:gesture:source:),
            ^NSDraggingSession *(id view, NSArray *items, id gesture, id source) {
                return beginDragging(items, source);
            });
}

__attribute__((constructor)) static void start(void) {
    const char *path = getenv("KALICAT_VERIFY_SOCKET");
    if (!path) return;
    unsetenv("DYLD_INSERT_LIBRARIES");
    keepOffTheScreen();
    passForTheFrontApp();
    writeDownWhatGoesOutside();
    answerInPlaceOfMacOS();
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        serve(path);
    });
}
