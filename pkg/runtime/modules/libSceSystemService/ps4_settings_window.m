// SPDX-License-Identifier: GPL-2.0-or-later
#import "ps4_settings_window.h"
#import <GameController/GameController.h>
#include "mactlou_version.h"
#include "ps4_language.h"
#include "ps4_pad_map.h"
#include "ps4_settings_logo.h"
#include "ps4_settings_text.h"
#include "recomp_runtime.h"

static NSString *const kProjectURL = @"https://github.com/solotsopa/MacTLOU";
static NSString *const kEngineURL = @"https://github.com/wie-project/PS4Recomp";
static const CGFloat kColumn = 340, kMargin = 24;

static NSString *text(Ps4SettingsText id) { return @(ps4_settings_text(ps4_host_ui_language(), id)); }

// A text that ends with a colon, without it.
static NSString *title(Ps4SettingsText id) {
    return [text(id) stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@": ：\u00a0"]];
}

int ps4_settings_connected_icons(double wait_s, NSString **name) {
    if (name) *name = nil;
    const CFAbsoluteTime until = CFAbsoluteTimeGetCurrent() + wait_s;
    for (;;) {
        GCController *found = nil;
        for (GCController *c in [GCController controllers]) {
            if (c.extendedGamepad && (!found || c == GCController.current)) found = c;
        }
        if (found) {
            if (name) *name = found.vendorName ?: found.productCategory;
            return ps4_pad_shows_playstation(found.productCategory.UTF8String) ? PS4_ICONS_PLAYSTATION : PS4_ICONS_XBOX;
        }
        if (CFAbsoluteTimeGetCurrent() >= until) return PS4_ICONS_PC;
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.02, true);
    }
}

static NSColor *green(void) { return [NSColor colorWithSRGBRed:0.55 green:0.81 blue:0.45 alpha:1]; }

static NSTextField *label(NSString *s, CGFloat size, NSFontWeight weight, NSColor *color) {
    NSTextField *l = [NSTextField wrappingLabelWithString:s];
    l.selectable = NO;
    l.font = [NSFont systemFontOfSize:size weight:weight];
    l.textColor = color;
    return l;
}

static NSImage *svg(const char *source) {
    return [[NSImage alloc] initWithData:[NSData dataWithBytes:source length:strlen(source)]];
}

static NSStackView *stack(NSUserInterfaceLayoutOrientation orientation, CGFloat spacing, NSArray<NSView *> *views) {
    NSStackView *s = [NSStackView stackViewWithViews:views];
    s.orientation = orientation;
    s.spacing = spacing;
    s.distribution = NSStackViewDistributionFill;
    s.alignment = orientation == NSUserInterfaceLayoutOrientationVertical ? NSLayoutAttributeLeading : NSLayoutAttributeCenterY;
    return s;
}

static void set_right_to_left(NSView *v) {
    v.userInterfaceLayoutDirection = NSUserInterfaceLayoutDirectionRightToLeft;
    for (NSView *s in v.subviews) set_right_to_left(s);
}

// The dark ground of the window: a little light from above, as in the game's menus.
@interface PS4SettingsGround : NSView
@end

@implementation PS4SettingsGround
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    NSGradient *g = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithSRGBRed:0.13 green:0.16 blue:0.15 alpha:1]
                                                  endingColor:[NSColor colorWithSRGBRed:0.06 green:0.07 blue:0.07 alpha:1]];
    [g drawInRect:self.bounds angle:-90];
}
@end

// A group of rows with thin lines between them.
@interface PS4SettingsCard : NSView
@end

@implementation PS4SettingsCard {
    NSArray<NSView *> *_rows;
}

- (instancetype)initWithRows:(NSArray<NSView *> *)rows {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    _rows = rows;
    NSStackView *s = stack(NSUserInterfaceLayoutOrientationVertical, 0, rows);
    s.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:s];
    for (NSView *r in rows) [r.widthAnchor constraintEqualToAnchor:s.widthAnchor].active = YES;
    [NSLayoutConstraint activateConstraints:@[
        [s.topAnchor constraintEqualToAnchor:self.topAnchor constant:4],
        [s.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-4],
        [s.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:14],
        [s.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-14],
        [self.widthAnchor constraintEqualToConstant:kColumn],
    ]];
    return self;
}

- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    [[NSColor colorWithWhite:1 alpha:0.06] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:10 yRadius:10] fill];
    [[NSColor colorWithWhite:1 alpha:0.09] setFill];
    for (NSUInteger i = 1; i < _rows.count; i++) {
        const NSRect r = [self convertRect:_rows[i].bounds fromView:_rows[i]];
        NSRectFillUsingOperation(NSMakeRect(14, NSMaxY(r), self.bounds.size.width - 28, 1), NSCompositingOperationSourceOver);
    }
}
@end

// A link that looks like one of the cards: the GitHub mark, a name, the address and an arrow.
@interface PS4SettingsLink : NSButton
@property(nonatomic) NSURL *url;
@end

@implementation PS4SettingsLink
- (void)resetCursorRects { [self addCursorRect:self.bounds cursor:NSCursor.pointingHandCursor]; }
@end

@implementation PS4SettingsWindow {
    Ps4SettingsView _view;
    NSSegmentedControl *_metal;
    NSPopUpButton *_icons;
    NSTextField *_iconsNote, *_speedValue;
    NSSwitch *_pro, *_upscale, *_hud, *_vibration, *_mouse;
    NSSlider *_speed;
    id _connected, _disconnected;
}

- (instancetype)initWithView:(const Ps4SettingsView *)view {
    self = [super initWithContentRect:NSMakeRect(0, 0, 2 * kColumn + 3 * kMargin, 400)
                            styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskFullSizeContentView
                              backing:NSBackingStoreBuffered
                                defer:YES];
    if (!self) return nil;
    _view = *view;
    self.title = text(ST_TITLE);
    self.titleVisibility = NSWindowTitleHidden;
    self.titlebarAppearsTransparent = YES;
    self.releasedWhenClosed = NO;
    self.movableByWindowBackground = !view->in_game;
    self.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.preventsApplicationTerminationWhenModal = NO;

    NSStackView *columns = stack(NSUserInterfaceLayoutOrientationHorizontal, kMargin, @[[self picture], [self controls]]);
    columns.alignment = NSLayoutAttributeTop;
    NSStackView *all = stack(NSUserInterfaceLayoutOrientationVertical, 20, @[[self header], columns, [self links], [self buttons]]);
    all.alignment = NSLayoutAttributeCenterX;
    all.translatesAutoresizingMaskIntoConstraints = NO;
    PS4SettingsGround *ground = [[PS4SettingsGround alloc] initWithFrame:self.contentView.bounds];
    [ground addSubview:all];
    [NSLayoutConstraint activateConstraints:@[
        [all.topAnchor constraintEqualToAnchor:ground.topAnchor constant:26],
        [all.bottomAnchor constraintEqualToAnchor:ground.bottomAnchor constant:-20],
        [all.leadingAnchor constraintEqualToAnchor:ground.leadingAnchor constant:kMargin],
        [all.trailingAnchor constraintEqualToAnchor:ground.trailingAnchor constant:-kMargin],
    ]];
    if (ps4_host_ui_language() == PS4_LANG_ARABIC) set_right_to_left(ground);
    self.contentView = ground;
    [self setContentSize:ground.fittingSize];

    __weak PS4SettingsWindow *me = self;
    void (^changed)(NSNotification *) = ^(NSNotification *n) {
        (void)n;
        [me showIcons];
    };
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    _connected = [center addObserverForName:GCControllerDidConnectNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:changed];
    _disconnected = [center addObserverForName:GCControllerDidDisconnectNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:changed];
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:_connected];
    [NSNotificationCenter.defaultCenter removeObserver:_disconnected];
}

- (BOOL)canBecomeKeyWindow { return YES; }

// MARK: parts

- (NSView *)header {
    NSImage *logo = svg(kLogoSvg);
    NSView *mark;
    if (logo.size.width > 0) {
        const CGFloat w = 236;
        NSImageView *v = [NSImageView imageViewWithImage:logo];
        v.imageScaling = NSImageScaleProportionallyUpOrDown;
        v.accessibilityLabel = @"MacTLOU";
        [v.widthAnchor constraintEqualToConstant:w].active = YES;
        [v.heightAnchor constraintEqualToConstant:w * logo.size.height / logo.size.width].active = YES;
        mark = v;
    } else {
        mark = label(@"MacTLOU", 34, NSFontWeightHeavy, NSColor.labelColor);
    }
    NSTextField *line = label([NSString stringWithFormat:@"The Last of Us Remastered   ·   %@ %s", title(ST_VERSION), MACTLOU_VERSION], 12,
                              NSFontWeightRegular, NSColor.secondaryLabelColor);
    NSStackView *s = stack(NSUserInterfaceLayoutOrientationVertical, 6, @[mark, line]);
    s.alignment = NSLayoutAttributeCenterX;
    return s;
}

- (NSSwitch *)switchFor:(Ps4SettingsText)id on:(bool)on locked:(bool)locked {
    NSSwitch *s = [[NSSwitch alloc] init];
    s.controlSize = NSControlSizeSmall;
    s.state = on ? NSControlStateValueOn : NSControlStateValueOff;
    s.enabled = !locked;
    s.accessibilityLabel = title(id);
    return s;
}

- (NSSegmentedControl *)segments:(NSArray<NSString *> *)names selected:(NSInteger)selected locked:(bool)locked label:(Ps4SettingsText)id {
    NSSegmentedControl *c = [NSSegmentedControl segmentedControlWithLabels:names trackingMode:NSSegmentSwitchTrackingSelectOne target:nil action:nil];
    c.selectedSegment = selected;
    c.enabled = !locked;
    c.accessibilityLabel = title(id);
    return c;
}

// A row: the name (and a note under it) at the left, the control at the right.
- (NSView *)row:(Ps4SettingsText)id note:(NSTextField *)note control:(NSView *)control {
    NSTextField *name = label(title(id), 13, NSFontWeightRegular, NSColor.labelColor);
    NSStackView *names = stack(NSUserInterfaceLayoutOrientationVertical, 2, note ? @[name, note] : @[name]);
    NSView *row = [[NSView alloc] init];
    for (NSView *v in @[names, control]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [row addSubview:v];
    }
    [control setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [control setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [NSLayoutConstraint activateConstraints:@[
        [names.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
        [names.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [names.topAnchor constraintGreaterThanOrEqualToAnchor:row.topAnchor constant:7],
        [names.trailingAnchor constraintEqualToAnchor:control.leadingAnchor constant:-12],
        [control.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
        [control.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [control.topAnchor constraintGreaterThanOrEqualToAnchor:row.topAnchor constant:6],
        [row.heightAnchor constraintGreaterThanOrEqualToConstant:38],
    ]];
    NSLayoutConstraint *low = [row.heightAnchor constraintEqualToConstant:38];
    low.priority = NSLayoutPriorityDefaultLow;
    low.active = YES;
    return row;
}

- (NSView *)section:(Ps4SettingsText)id rows:(NSArray<NSView *> *)rows {
    NSTextField *name = label(text(id), 13, NSFontWeightSemibold, green());
    return stack(NSUserInterfaceLayoutOrientationVertical, 8, @[name, [[PS4SettingsCard alloc] initWithRows:rows]]);
}

- (NSView *)picture {
    const Ps4SettingsFile *s = &_view.shown;
    _metal = [self segments:@[@"Metal 3", @"Metal 4"] selected:s->metal == 4 ? 1 : 0 locked:_view.locked.metal label:ST_GFX_BACKEND];
    _pro = [self switchFor:ST_PRO on:s->pro locked:_view.locked.pro];
    _upscale = [self switchFor:ST_UPSCALE on:s->upscale locked:_view.locked.upscale];
    _hud = [self switchFor:ST_HUD on:s->hud locked:_view.locked.hud];
    return [self section:ST_PICTURE rows:@[
        [self row:ST_GFX_BACKEND note:nil control:_metal],
        [self row:ST_PRO note:nil control:_pro],
        [self row:ST_UPSCALE note:nil control:_upscale],
        [self row:ST_HUD note:nil control:_hud],
    ]];
}

- (NSView *)controls {
    const Ps4SettingsFile *s = &_view.shown;
    NSMutableArray<NSView *> *rows = [NSMutableArray array];
    if (_view.icon_sets[PS4_ICONS_XBOX] || _view.icon_sets[PS4_ICONS_PC]) {
        _icons = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
        [_icons addItemWithTitle:text(ST_AUTOMATIC)];
        _icons.lastItem.tag = PS4_ICONS_AUTO;
        [_icons.menu addItem:NSMenuItem.separatorItem];
        static const char *const names[PS4_ICONS_AUTO] = {"PlayStation", "Xbox", "PC"};
        for (int i = 0; i < PS4_ICONS_AUTO; i++) {
            if (i != PS4_ICONS_PLAYSTATION && !_view.icon_sets[i]) continue;
            [_icons addItemWithTitle:@(names[i])];
            _icons.lastItem.tag = i;
        }
        if (![_icons selectItemWithTag:s->icons]) [_icons selectItemWithTag:PS4_ICONS_PLAYSTATION];
        _icons.enabled = !_view.locked.icons;
        _icons.accessibilityLabel = title(ST_BUTTON_ICONS);
        _icons.target = self;
        _icons.action = @selector(iconsChanged:);
        _iconsNote = label(@" ", 11, NSFontWeightRegular, NSColor.secondaryLabelColor);
        [rows addObject:[self row:ST_BUTTON_ICONS note:_iconsNote control:_icons]];
        [self showIcons];
    }
    _vibration = [self switchFor:ST_VIBRATION on:s->vibration locked:_view.locked.vibration];
    _mouse = [self switchFor:ST_MOUSE_PAD on:s->mouse_pad locked:_view.locked.mouse_pad];
    _speed = [NSSlider sliderWithValue:s->mouse_speed minValue:PS4_MOUSE_SPEED_MIN maxValue:PS4_MOUSE_SPEED_MAX target:self action:@selector(speedChanged:)];
    _speed.controlSize = NSControlSizeSmall;
    _speed.accessibilityLabel = title(ST_MOUSE_SPEED);
    [_speed.widthAnchor constraintEqualToConstant:110].active = YES;
    _speedValue = [NSTextField labelWithString:@""];
    _speedValue.font = [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightRegular];
    _speedValue.textColor = NSColor.secondaryLabelColor;
    _speedValue.alignment = NSTextAlignmentRight;
    [_speedValue.widthAnchor constraintEqualToConstant:38].active = YES;
    [self speedChanged:nil];
    NSStackView *speed = stack(NSUserInterfaceLayoutOrientationHorizontal, 4, @[_speed, _speedValue]);
    [speed setHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [rows addObjectsFromArray:@[
        [self row:ST_VIBRATION note:nil control:_vibration],
        [self row:ST_MOUSE_PAD note:nil control:_mouse],
        [self row:ST_MOUSE_SPEED note:nil control:speed],
    ]];
    return [self section:ST_CONTROLS rows:rows];
}

- (PS4SettingsLink *)link:(NSString *)name about:(NSString *)about url:(NSString *)url {
    PS4SettingsLink *b = [PS4SettingsLink buttonWithTitle:@"" target:self action:@selector(openLink:)];
    b.url = [NSURL URLWithString:url];
    b.bordered = NO;
    b.accessibilityLabel = [NSString stringWithFormat:@"%@, GitHub", name];
    b.toolTip = url;
    b.wantsLayer = YES;
    b.layer.backgroundColor = [NSColor colorWithWhite:1 alpha:0.06].CGColor;
    b.layer.cornerRadius = 10;
    NSImage *github = svg(kGitHubSvg);
    github.template = YES;
    NSImageView *mark = [NSImageView imageViewWithImage:github ?: [NSImage imageWithSystemSymbolName:@"link" accessibilityDescription:nil]];
    mark.contentTintColor = NSColor.labelColor;
    NSImageView *arrow = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:@"arrow.up.right" accessibilityDescription:nil]];
    arrow.contentTintColor = NSColor.tertiaryLabelColor;
    NSStackView *words = stack(NSUserInterfaceLayoutOrientationVertical, 1, @[
        label(name, 13, NSFontWeightSemibold, NSColor.labelColor), label(about, 11, NSFontWeightRegular, NSColor.secondaryLabelColor)
    ]);
    for (NSView *v in @[mark, words, arrow]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        v.accessibilityElement = NO;
        [b addSubview:v];
    }
    [NSLayoutConstraint activateConstraints:@[
        [b.widthAnchor constraintEqualToConstant:kColumn],
        [b.heightAnchor constraintEqualToAnchor:words.heightAnchor constant:20],
        [mark.leadingAnchor constraintEqualToAnchor:b.leadingAnchor constant:14],
        [mark.centerYAnchor constraintEqualToAnchor:b.centerYAnchor],
        [mark.widthAnchor constraintEqualToConstant:24],
        [mark.heightAnchor constraintEqualToConstant:24],
        [words.leadingAnchor constraintEqualToAnchor:mark.trailingAnchor constant:12],
        [words.centerYAnchor constraintEqualToAnchor:b.centerYAnchor],
        [words.trailingAnchor constraintLessThanOrEqualToAnchor:arrow.leadingAnchor constant:-8],
        [arrow.trailingAnchor constraintEqualToAnchor:b.trailingAnchor constant:-14],
        [arrow.centerYAnchor constraintEqualToAnchor:b.centerYAnchor],
    ]];
    return b;
}

- (NSView *)links {
    NSStackView *cards = stack(NSUserInterfaceLayoutOrientationHorizontal, kMargin, @[
        [self link:@"MacTLOU" about:@"github.com/solotsopa/MacTLOU" url:kProjectURL],
        [self link:@"PS4Recomp" about:@"github.com/wie-project/PS4Recomp" url:kEngineURL],
    ]);
    NSTextField *made = label(text(ST_MADE_WITH), 11, NSFontWeightRegular, NSColor.tertiaryLabelColor);
    NSStackView *s = stack(NSUserInterfaceLayoutOrientationVertical, 10, @[cards, made]);
    s.alignment = NSLayoutAttributeCenterX;
    return s;
}

- (NSView *)buttons {
    NSTextField *note = label(_view.in_game ? text(ST_RUNNING) : text(ST_HINT), 11, NSFontWeightRegular, NSColor.secondaryLabelColor);
    [note setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    [note setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSButton *ok = [NSButton buttonWithTitle:text(ST_OK) target:self action:@selector(finish:)];
    ok.keyEquivalent = @"\r";
    ok.tag = 1;
    NSMutableArray<NSView *> *views = [@[note] mutableCopy];
    if (_view.in_game) {
        NSButton *cancel = [NSButton buttonWithTitle:text(ST_CANCEL) target:self action:@selector(finish:)];
        cancel.keyEquivalent = @"\033";
        [views addObject:cancel];
    }
    [views addObject:ok];
    for (NSUInteger i = 1; i < views.count; i++) {
        ((NSButton *)views[i]).controlSize = NSControlSizeLarge;
        [views[i].widthAnchor constraintGreaterThanOrEqualToConstant:92].active = YES;
        [views[i] setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    }
    NSStackView *s = stack(NSUserInterfaceLayoutOrientationHorizontal, 10, views);
    [s.widthAnchor constraintEqualToConstant:2 * kColumn + kMargin].active = YES;
    return s;
}

// MARK: actions

- (void)speedChanged:(id)sender {
    (void)sender;
    _speedValue.stringValue = [NSString stringWithFormat:@"%ld%%", lround(_speed.doubleValue)];
}

- (void)iconsChanged:(id)sender {
    (void)sender;
    [self showIcons];
}

// The note under the icons: the controller they follow, and whether they need a restart.
- (void)showIcons {
    if (!_icons) return;
    NSString *controller;
    const int connected = ps4_settings_connected_icons(0, &controller);
    const bool automatic = _icons.selectedTag == PS4_ICONS_AUTO;
    int set = automatic ? connected : (int)_icons.selectedTag;
    if (!_view.icon_sets[set]) set = PS4_ICONS_PLAYSTATION;
    NSString *who = controller ?: text(ST_KEYBOARD_MOUSE);
    const bool later = _view.icons_in_use >= 0 && set != _view.icons_in_use;
    if (later) {
        _iconsNote.stringValue = automatic ? [NSString stringWithFormat:@"%@ · %@", who, text(ST_AFTER_RESTART)] : text(ST_AFTER_RESTART);
    } else {
        _iconsNote.stringValue = automatic ? who : @"";
    }
    _iconsNote.hidden = _iconsNote.stringValue.length == 0;
    _iconsNote.textColor = later ? green() : NSColor.secondaryLabelColor;
}

- (void)openLink:(PS4SettingsLink *)sender { [NSWorkspace.sharedWorkspace openURL:sender.url]; }

- (void)finish:(NSButton *)sender {
    void (^done)(BOOL) = self.done;
    self.done = nil;
    if (done) done(sender.tag == 1);
}

- (void)read:(Ps4SettingsFile *)s {
    if (!_view.locked.metal) s->metal = _metal.selectedSegment == 1 ? 4 : 3;
    if (!_view.locked.pro) s->pro = _pro.state == NSControlStateValueOn;
    if (!_view.locked.upscale) s->upscale = _upscale.state == NSControlStateValueOn;
    if (!_view.locked.hud) s->hud = _hud.state == NSControlStateValueOn;
    if (_icons && !_view.locked.icons) s->icons = (int)_icons.selectedTag;
    if (!_view.locked.vibration) s->vibration = _vibration.state == NSControlStateValueOn;
    if (!_view.locked.mouse_pad) s->mouse_pad = _mouse.state == NSControlStateValueOn;
    s->mouse_speed = (int)lround(_speed.doubleValue);
}

@end
