#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <math.h>
#import <notify.h>
#import "FTConfig.h"

@interface FTAppPickerController : UITableViewController <UISearchBarDelegate>
@property(nonatomic, copy) void (^onChange)(void);
@property(nonatomic, strong) NSMutableArray<NSDictionary *> *apps;
@property(nonatomic, strong) NSMutableArray<NSDictionary *> *filteredApps;
@property(nonatomic, strong) NSMutableSet<NSString *> *selectedIDs;
@property(nonatomic, strong) UISearchBar *searchBar;
@end

static const float FTMinSliderValue = 0.1f;
static const float FTMaxSliderValue = 3.0f;
static const float FTMinStrobeFrequency = 0.0f;
static const float FTMaxStrobeFrequency = 15.0f;
static const float FTMinNotifyFrequency = 0.0f;
static const float FTMaxNotifyFrequency = 15.0f;
static const float FTMinNotifyCount = 0.0f;
static const float FTMaxNotifyCount = 10.0f;
static const char *FTSettingsChangedNotification = "com.ntonia.fadetorch.settingschanged";

static UIColor *FTAccentBlue(void) {
    return UIColor.systemBlueColor;
}

static UIColor *FTTextPrimary(void) {
    return UIColor.labelColor;
}

static UIColor *FTTextSecondary(void) {
    return UIColor.secondaryLabelColor;
}

static void FTPostSettingsChanged(void) {
    notify_post(FTSettingsChangedNotification);
}

@interface FTPreferencesController : UIViewController
@property(nonatomic, strong) CAGradientLayer *backgroundGradient;
@property(nonatomic, strong) UISwitch *pluginSwitch;
@property(nonatomic, strong) UISwitch *enabledSwitch;
@property(nonatomic, strong) UISwitch *strobeSwitch;
@property(nonatomic, strong) UISwitch *notifySwitch;
@property(nonatomic, strong) UISwitch *notifyOnlySwitch;
@property(nonatomic, strong) UILabel *onValueLabel;
@property(nonatomic, strong) UISlider *onSlider;
@property(nonatomic, strong) UILabel *offValueLabel;
@property(nonatomic, strong) UISlider *offSlider;
@property(nonatomic, strong) UILabel *freqValueLabel;
@property(nonatomic, strong) UISlider *freqSlider;
@property(nonatomic, strong) UILabel *notifyFreqValueLabel;
@property(nonatomic, strong) UISlider *notifyFreqSlider;
@property(nonatomic, strong) UILabel *notifyCountValueLabel;
@property(nonatomic, strong) UISlider *notifyCountSlider;
@property(nonatomic, strong) UILabel *appDetailLabel;
@property(nonatomic, strong) UIView *pluginCard;
@property(nonatomic, strong) UIView *notifyCard;
@property(nonatomic, strong) UIView *strobeCard;
@property(nonatomic, strong) UIView *fadeCard;
@property(nonatomic, strong) UIView *specialCard;
@property(nonatomic, strong) UISwitch *unlockFlashSwitch;
@property(nonatomic, strong) UISwitch *muteFlashSwitch;
@property(nonatomic, strong) UISwitch *callFlashSwitch;
@property(nonatomic, strong) UILabel *specialFreqValueLabel;
@property(nonatomic, strong) UISlider *specialFreqSlider;
@property(nonatomic, strong) UILabel *specialCountValueLabel;
@property(nonatomic, strong) UISlider *specialCountSlider;
@property(nonatomic, assign) float lastSpecialFreqValue;
@property(nonatomic, assign) NSInteger lastSpecialCount;
@property(nonatomic, strong) UISelectionFeedbackGenerator *sliderHaptics;
@property(nonatomic, assign) float lastOnValue;
@property(nonatomic, assign) float lastOffValue;
@property(nonatomic, assign) float lastFreqValue;
@property(nonatomic, assign) float lastNotifyFreqValue;
@property(nonatomic, assign) NSInteger lastNotifyCount;
@end

@implementation FTPreferencesController

// PreferenceLoader / Settings compatibility stubs.
- (void)setSpecifier:(id)specifier {}
- (void)setParentController:(id)parentController {}
- (void)setRootController:(id)rootController {}
- (void)setPreferenceValue:(id)value specifier:(id)specifier {}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadSettings];
    [self updateAppCount];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.backgroundGradient.frame = self.view.bounds;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (@available(iOS 13.0, *)) {
        if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
            BOOL dark = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
            self.backgroundGradient.colors = dark ? @[
                (id)[UIColor colorWithRed:0.07 green:0.10 blue:0.18 alpha:1.0].CGColor,
                (id)[UIColor colorWithRed:0.10 green:0.14 blue:0.23 alpha:1.0].CGColor,
                (id)[UIColor colorWithRed:0.06 green:0.08 blue:0.14 alpha:1.0].CGColor
            ] : @[
                (id)[UIColor colorWithRed:0.85 green:0.92 blue:1.00 alpha:1.0].CGColor,
                (id)[UIColor colorWithRed:0.94 green:0.97 blue:1.00 alpha:1.0].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:1.0].CGColor
            ];
        }
    }
}

static UILabel *FTMakeLabel(NSString *text, UIFont *font, UIColor *color) {
    UILabel *label = [UILabel new];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.text = text;
    label.font = font;
    label.textColor = color;
    return label;
}

static UIVisualEffect *FTCardBlurEffect(void) {
    if (@available(iOS 13.0, *)) {
        return [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial];
    }
    return [UIBlurEffect effectWithStyle:UIBlurEffectStyleLight];
}

static UIView *FTMakeCard(void) {
    UIView *card = [UIView new];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = [UIColor clearColor];
    card.layer.cornerRadius = 22.0;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.shadowColor = [UIColor colorWithRed:0.16 green:0.35 blue:0.62 alpha:1.0].CGColor;
    card.layer.shadowOpacity = 0.12;
    card.layer.shadowRadius = 10.0;
    card.layer.shadowOffset = CGSizeMake(0.0, 4.0);

    UIVisualEffectView *blurView = [[UIVisualEffectView alloc] initWithEffect:FTCardBlurEffect()];
    blurView.translatesAutoresizingMaskIntoConstraints = NO;
    blurView.clipsToBounds = YES;
    blurView.layer.cornerRadius = 22.0;
    blurView.layer.cornerCurve = kCACornerCurveContinuous;
    blurView.layer.borderWidth = 1.0;
    blurView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.96].CGColor;
    [card addSubview:blurView];
    [NSLayoutConstraint activateConstraints:@[
        [blurView.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [blurView.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [blurView.topAnchor constraintEqualToAnchor:card.topAnchor],
        [blurView.bottomAnchor constraintEqualToAnchor:card.bottomAnchor]
    ]];

    if (@available(iOS 13.0, *)) {
        blurView.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
            return traits.userInterfaceStyle == UIUserInterfaceStyleDark
                ? [UIColor colorWithRed:0.15 green:0.18 blue:0.26 alpha:0.22]
                : [UIColor colorWithRed:1.00 green:0.999 blue:0.99 alpha:0.82];
        }];
    } else {
        blurView.backgroundColor = [UIColor colorWithRed:1.0 green:0.995 blue:0.97 alpha:0.82];
    }
    return card;
}

static UIStackView *FTMakeHorizontalRow(void) {
    UIStackView *row = [[UIStackView alloc] init];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 10.0;
    return row;
}

static UIStackView *FTMakeVerticalStack(CGFloat spacing) {
    UIStackView *stack = [[UIStackView alloc] init];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = spacing;
    return stack;
}

static UIImage *FTThumbImage(void) {
    static UIImage *thumb;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        CGSize size = CGSizeMake(20.0, 20.0);
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
        thumb = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
            CGContextRef ctx = context.CGContext;
            [[UIColor colorWithRed:0.55 green:0.82 blue:1.0 alpha:0.42] setFill];
            CGContextFillEllipseInRect(ctx, CGRectMake(1.0, 1.0, 18.0, 18.0));
            CGContextSaveGState(ctx);
            CGContextSetShadowWithColor(ctx, CGSizeMake(0.0, 1.0), 2.5,
                                        [UIColor colorWithWhite:0.0 alpha:0.18].CGColor);
            [[UIColor whiteColor] setFill];
            CGContextFillEllipseInRect(ctx, CGRectMake(4.0, 4.0, 12.0, 12.0));
            CGContextRestoreGState(ctx);
        }];
    });
    return thumb;
}

static UISlider *FTMakeSlider(float minimum, float maximum, id target, SEL action) {
    UISlider *slider = [UISlider new];
    slider.translatesAutoresizingMaskIntoConstraints = NO;
    slider.minimumValue = minimum;
    slider.maximumValue = maximum;
    slider.continuous = YES;
    slider.minimumTrackTintColor = FTAccentBlue();
    slider.maximumTrackTintColor = [UIColor colorWithRed:0.86 green:0.90 blue:0.96 alpha:1.0];
    [slider setThumbImage:FTThumbImage() forState:UIControlStateNormal];
    [slider setThumbImage:FTThumbImage() forState:UIControlStateHighlighted];
    [slider.heightAnchor constraintEqualToConstant:20.0].active = YES;
    [slider addTarget:target action:action forControlEvents:UIControlEventValueChanged];
    return slider;
}

static UISwitch *FTMakeSwitch(id target, SEL action) {
    UISwitch *toggle = [UISwitch new];
    toggle.translatesAutoresizingMaskIntoConstraints = NO;
    toggle.onTintColor = [UIColor systemGreenColor];
    [toggle addTarget:target action:action forControlEvents:UIControlEventValueChanged];
    [toggle setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [toggle setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    return toggle;
}

static UILabel *FTMakeValueLabel(NSString *text) {
    UILabel *label = FTMakeLabel(text, [UIFont monospacedDigitSystemFontOfSize:13.0 weight:UIFontWeightSemibold], FTAccentBlue());
    label.textAlignment = NSTextAlignmentRight;
    [label setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [label setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    return label;
}

static UIImage *FTLoadHeroImage(void) {
    NSBundle *bundle = [NSBundle bundleForClass:[FTPreferencesController class]];
    UIImage *image = [UIImage imageNamed:@"FadeTorchHero" inBundle:bundle compatibleWithTraitCollection:nil];
    if (!image) {
        image = [UIImage imageNamed:@"FadeTorchHero.png" inBundle:bundle compatibleWithTraitCollection:nil];
    }
    return image;
}

- (UIView *)cardWithContent:(UIView *)content {
    UIView *card = FTMakeCard();
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:content];
    [card bringSubviewToFront:content];
    [NSLayoutConstraint activateConstraints:@[
        [content.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14.0],
        [content.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14.0],
        [content.topAnchor constraintEqualToAnchor:card.topAnchor constant:6.0],
        [content.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-6.0]
    ]];
    return card;
}

- (UIView *)compactDivider {
    UIView *line = [UIView new];
    line.translatesAutoresizingMaskIntoConstraints = NO;
    line.backgroundColor = [UIColor colorWithRed:0.84 green:0.89 blue:0.95 alpha:0.75];
    [line.heightAnchor constraintEqualToConstant:1.0 / UIScreen.mainScreen.scale].active = YES;
    return line;
}

- (UIStackView *)switchRowWithTitle:(NSString *)title toggle:(UISwitch *)toggle {
    UIStackView *row = FTMakeHorizontalRow();
    UILabel *titleLabel = FTMakeLabel(title, [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold], FTTextPrimary());
    [titleLabel setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [row addArrangedSubview:titleLabel];
    [row addArrangedSubview:toggle];
    return row;
}

- (UIStackView *)sliderBlockWithTitle:(NSString *)title valueLabel:(UILabel *)valueLabel slider:(UISlider *)slider {
    UIStackView *block = FTMakeVerticalStack(0.0);
    UIStackView *header = FTMakeHorizontalRow();
    UILabel *titleLabel = FTMakeLabel(title, [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold], FTTextPrimary());
    [titleLabel setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [header addArrangedSubview:titleLabel];
    [header addArrangedSubview:valueLabel];
    [block addArrangedSubview:header];
    [block addArrangedSubview:slider];
    [block setCustomSpacing:0.0 afterView:header];
    return block;
}

- (UIControl *)navigationRowWithTitle:(NSString *)title detailLabel:(UILabel *)detailLabel {
    UIControl *row = [UIControl new];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    UIStackView *stack = FTMakeHorizontalRow();
    stack.userInteractionEnabled = NO;
    UILabel *titleLabel = FTMakeLabel(title, [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold], FTTextPrimary());
    [titleLabel setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    UILabel *chevron = FTMakeLabel(@"›", [UIFont systemFontOfSize:22.0 weight:UIFontWeightRegular], [UIColor colorWithWhite:0.62 alpha:1.0]);
    [chevron setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [stack addArrangedSubview:titleLabel];
    [stack addArrangedSubview:detailLabel];
    [stack addArrangedSubview:chevron];
    [row addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:row.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:row.bottomAnchor],
        [row.heightAnchor constraintGreaterThanOrEqualToConstant:30.0]
    ]];
    [row addTarget:self action:@selector(openAppPicker) forControlEvents:UIControlEventTouchUpInside];
    return row;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"手电筒调试";
    self.sliderHaptics = [UISelectionFeedbackGenerator new];
    [self.sliderHaptics prepare];

    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    CAGradientLayer *gradient = [CAGradientLayer layer];
    if (@available(iOS 13.0, *)) {
        BOOL dark = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
        gradient.colors = dark ? @[
            (id)[UIColor colorWithRed:0.07 green:0.10 blue:0.18 alpha:1.0].CGColor,
            (id)[UIColor colorWithRed:0.10 green:0.14 blue:0.23 alpha:1.0].CGColor,
            (id)[UIColor colorWithRed:0.06 green:0.08 blue:0.14 alpha:1.0].CGColor
        ] : @[
            (id)[UIColor colorWithRed:0.85 green:0.92 blue:1.00 alpha:1.0].CGColor,
            (id)[UIColor colorWithRed:0.94 green:0.97 blue:1.00 alpha:1.0].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:1.0].CGColor
        ];
    } else {
        gradient.colors = @[(id)[UIColor colorWithRed:0.88 green:0.94 blue:1.0 alpha:1.0].CGColor,
                            (id)[UIColor whiteColor].CGColor];
    }
    gradient.locations = @[@0.0, @0.45, @1.0];
    gradient.startPoint = CGPointMake(0.5, 0.0);
    gradient.endPoint = CGPointMake(0.5, 1.0);
    [self.view.layer insertSublayer:gradient atIndex:0];
    self.backgroundGradient = gradient;

    UIScrollView *scrollView = [UIScrollView new];
    scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    scrollView.alwaysBounceVertical = YES;
    scrollView.showsVerticalScrollIndicator = NO;
    scrollView.backgroundColor = [UIColor clearColor];
    [self.view addSubview:scrollView];

    UIStackView *stack = FTMakeVerticalStack(14.0);
    [scrollView addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scrollView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.leadingAnchor constant:30.0],
        [stack.trailingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.trailingAnchor constant:-30.0],
        [stack.topAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.topAnchor constant:2.0],
        [stack.bottomAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.bottomAnchor constant:-8.0],
        [stack.widthAnchor constraintEqualToAnchor:scrollView.frameLayoutGuide.widthAnchor constant:-60.0]
    ]];

    // Small centered header, leaving most of the screen for controls.
    UIStackView *hero = FTMakeVerticalStack(1.0);
    hero.alignment = UIStackViewAlignmentCenter;
    UIImage *heroImage = FTLoadHeroImage();
    if (heroImage) {
        UIImageView *iconView = [[UIImageView alloc] initWithImage:heroImage];
        iconView.translatesAutoresizingMaskIntoConstraints = NO;
        iconView.contentMode = UIViewContentModeScaleAspectFit;
        iconView.layer.shadowColor = [UIColor blackColor].CGColor;
        iconView.layer.shadowOpacity = 0.18;
        iconView.layer.shadowRadius = 9.0;
        iconView.layer.shadowOffset = CGSizeMake(0.0, 4.0);
        iconView.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 56, 56) cornerRadius: 13].CGPath;
        [NSLayoutConstraint activateConstraints:@[
            [iconView.widthAnchor constraintEqualToConstant:56.0],
            [iconView.heightAnchor constraintEqualToConstant:56.0]
        ]];
        [hero addArrangedSubview:iconView];
        [hero setCustomSpacing:2.0 afterView:iconView];
    }
    UILabel *titleLabel = FTMakeLabel(@"手电筒调试", [UIFont systemFontOfSize:20.0 weight:UIFontWeightBold], FTTextPrimary());
    titleLabel.textAlignment = NSTextAlignmentCenter;
    [hero addArrangedSubview:titleLabel];
    NSBundle *selfBundle = [NSBundle bundleForClass:[self class]];
    NSString *version = selfBundle.infoDictionary[@"CFBundleShortVersionString"] ?: @"1.7.1";
    UILabel *meta = FTMakeLabel([NSString stringWithFormat:@"版本 %@ · 作者 Ntonia", version],
                                [UIFont systemFontOfSize:10.5 weight:UIFontWeightRegular], FTTextSecondary());
    meta.textAlignment = NSTextAlignmentCenter;
    [hero addArrangedSubview:meta];
    [stack addArrangedSubview:hero];
    [stack setCustomSpacing:3.0 afterView:hero];

    // Five separate, short frosted cards. Keep the row spacing compact without merging modes.
    UIStackView *pluginStack = FTMakeVerticalStack(0.0);
    self.pluginSwitch = FTMakeSwitch(self, @selector(pluginChanged:));
    [pluginStack addArrangedSubview:[self switchRowWithTitle:@"插件开启" toggle:self.pluginSwitch]];
    self.pluginCard = [self cardWithContent:pluginStack];
    [stack addArrangedSubview:self.pluginCard];

    UIStackView *notifyStack = FTMakeVerticalStack(2.0);
    self.notifySwitch = FTMakeSwitch(self, @selector(notifyChanged:));
    [notifyStack addArrangedSubview:[self switchRowWithTitle:@"通知闪烁" toggle:self.notifySwitch]];
    self.notifyOnlySwitch = FTMakeSwitch(self, @selector(notifyOnlyChanged:));
    [notifyStack addArrangedSubview:[self switchRowWithTitle:@"指定app" toggle:self.notifyOnlySwitch]];
    self.appDetailLabel = FTMakeValueLabel(@"已选 0 个");
    self.appDetailLabel.textColor = FTAccentBlue();
    [notifyStack addArrangedSubview:[self navigationRowWithTitle:@"选择app" detailLabel:self.appDetailLabel]];
    self.notifyFreqValueLabel = FTMakeValueLabel(@"5.0 Hz");
    self.notifyFreqSlider = FTMakeSlider(FTMinNotifyFrequency, FTMaxNotifyFrequency, self, @selector(notifyFreqSliderChanged:));
    [notifyStack addArrangedSubview:[self sliderBlockWithTitle:@"闪烁频率" valueLabel:self.notifyFreqValueLabel slider:self.notifyFreqSlider]];
    self.notifyCountValueLabel = FTMakeValueLabel(@"3 次");
    self.notifyCountSlider = FTMakeSlider(FTMinNotifyCount, FTMaxNotifyCount, self, @selector(notifyCountSliderChanged:));
    [notifyStack addArrangedSubview:[self sliderBlockWithTitle:@"闪烁次数" valueLabel:self.notifyCountValueLabel slider:self.notifyCountSlider]];
    self.notifyCard = [self cardWithContent:notifyStack];
    [stack addArrangedSubview:self.notifyCard];

    UIStackView *strobeStack = FTMakeVerticalStack(2.0);
    self.strobeSwitch = FTMakeSwitch(self, @selector(strobeChanged:));
    [strobeStack addArrangedSubview:[self switchRowWithTitle:@"闪光灯模式" toggle:self.strobeSwitch]];
    self.freqValueLabel = FTMakeValueLabel(@"5.0 Hz");
    self.freqSlider = FTMakeSlider(FTMinStrobeFrequency, FTMaxStrobeFrequency, self, @selector(freqSliderChanged:));
    [strobeStack addArrangedSubview:[self sliderBlockWithTitle:@"闪光频率" valueLabel:self.freqValueLabel slider:self.freqSlider]];
    self.strobeCard = [self cardWithContent:strobeStack];
    [stack addArrangedSubview:self.strobeCard];

    UIStackView *fadeStack = FTMakeVerticalStack(2.0);
    self.enabledSwitch = FTMakeSwitch(self, @selector(enabledChanged:));
    [fadeStack addArrangedSubview:[self switchRowWithTitle:@"缓亮缓灭模式" toggle:self.enabledSwitch]];
    self.onValueLabel = FTMakeValueLabel(@"0.8 秒");
    self.onSlider = FTMakeSlider(FTMinSliderValue, FTMaxSliderValue, self, @selector(onSliderChanged:));
    [fadeStack addArrangedSubview:[self sliderBlockWithTitle:@"缓亮时长" valueLabel:self.onValueLabel slider:self.onSlider]];
    self.offValueLabel = FTMakeValueLabel(@"0.8 秒");
    self.offSlider = FTMakeSlider(FTMinSliderValue, FTMaxSliderValue, self, @selector(offSliderChanged:));
    [fadeStack addArrangedSubview:[self sliderBlockWithTitle:@"缓灭时长" valueLabel:self.offValueLabel slider:self.offSlider]];
    self.fadeCard = [self cardWithContent:fadeStack];
    [stack addArrangedSubview:self.fadeCard];

    UIStackView *specialStack = FTMakeVerticalStack(2.0);
    self.unlockFlashSwitch = FTMakeSwitch(self, @selector(unlockFlashChanged:));
    [specialStack addArrangedSubview:[self switchRowWithTitle:@"解锁闪烁" toggle:self.unlockFlashSwitch]];
    self.muteFlashSwitch = FTMakeSwitch(self, @selector(muteFlashChanged:));
    [specialStack addArrangedSubview:[self switchRowWithTitle:@"静音闪烁" toggle:self.muteFlashSwitch]];
    self.callFlashSwitch = FTMakeSwitch(self, @selector(callFlashChanged:));
    [specialStack addArrangedSubview:[self switchRowWithTitle:@"来电闪烁" toggle:self.callFlashSwitch]];
    self.specialFreqValueLabel = FTMakeValueLabel(@"5.0 Hz");
    self.specialFreqSlider = FTMakeSlider(FTMinNotifyFrequency, FTMaxNotifyFrequency, self, @selector(specialFreqSliderChanged:));
    [specialStack addArrangedSubview:[self sliderBlockWithTitle:@"闪烁频率" valueLabel:self.specialFreqValueLabel slider:self.specialFreqSlider]];
    self.specialCountValueLabel = FTMakeValueLabel(@"3 次");
    self.specialCountSlider = FTMakeSlider(FTMinNotifyCount, FTMaxNotifyCount, self, @selector(specialCountSliderChanged:));
    [specialStack addArrangedSubview:[self sliderBlockWithTitle:@"闪烁次数" valueLabel:self.specialCountValueLabel slider:self.specialCountSlider]];
    self.specialCard = [self cardWithContent:specialStack];
    [stack addArrangedSubview:self.specialCard];

    [self reloadSettings];
    [self updateAppCount];
}

- (void)reloadSettings {
    self.pluginSwitch.on = FTConfigPluginEnabled();

    BOOL fade = FTConfigEnabled();
    BOOL strobe = FTConfigStrobeEnabled();
    if (fade && strobe) {
        fade = NO;
        FTConfigSetObject(@"enabled", @(NO));
    }
    self.enabledSwitch.on = fade;
    self.strobeSwitch.on = strobe;
    self.notifySwitch.on = FTConfigNotifyEnabled();
    self.notifyOnlySwitch.on = FTConfigNotifyOnlySelectedApps();

    float onDuration = (float)FTConfigOnDuration();
    self.onSlider.value = onDuration;
    self.onValueLabel.text = [NSString stringWithFormat:@"%.1f 秒", onDuration];
    self.lastOnValue = onDuration;

    float offDuration = (float)FTConfigOffDuration();
    self.offSlider.value = offDuration;
    self.offValueLabel.text = [NSString stringWithFormat:@"%.1f 秒", offDuration];
    self.lastOffValue = offDuration;

    float frequency = (float)FTConfigStrobeFrequency();
    self.freqSlider.value = frequency;
    self.freqValueLabel.text = [NSString stringWithFormat:@"%.1f Hz", frequency];
    self.lastFreqValue = frequency;

    float notifyFrequency = (float)FTConfigNotifyFrequency();
    self.notifyFreqSlider.value = notifyFrequency;
    self.notifyFreqValueLabel.text = [NSString stringWithFormat:@"%.1f Hz", notifyFrequency];
    self.lastNotifyFreqValue = notifyFrequency;

    NSInteger notifyCount = FTConfigNotifyCount();
    self.notifyCountSlider.value = (float)notifyCount;
    self.notifyCountValueLabel.text = [NSString stringWithFormat:@"%ld 次", (long)notifyCount];
    self.lastNotifyCount = notifyCount;

    self.unlockFlashSwitch.on = FTConfigUnlockFlashEnabled();
    self.muteFlashSwitch.on = FTConfigMuteFlashEnabled();
    self.callFlashSwitch.on = FTConfigCallFlashEnabled();

    float specialFrequency = (float)FTConfigSpecialFrequency();
    self.specialFreqSlider.value = specialFrequency;
    self.specialFreqValueLabel.text = [NSString stringWithFormat:@"%.1f Hz", specialFrequency];
    self.lastSpecialFreqValue = specialFrequency;

    NSInteger specialCount = FTConfigSpecialCount();
    self.specialCountSlider.value = (float)specialCount;
    self.specialCountValueLabel.text = [NSString stringWithFormat:@"%ld 次", (long)specialCount];
    self.lastSpecialCount = specialCount;

    [self updateCardAppearance];
    [self updateAppCount];
}

- (void)updateCardAppearance {
    CGFloat alpha = self.pluginSwitch.isOn ? 1.0 : 0.45;
    self.notifyCard.alpha = alpha;
    self.strobeCard.alpha = alpha;
    self.fadeCard.alpha = alpha;
    self.specialCard.alpha = alpha;
    self.pluginCard.alpha = 1.0;
}

- (void)updateAppCount {
    NSArray<NSString *> *apps = FTConfigNotifyApps();
    self.appDetailLabel.text = [NSString stringWithFormat:@"已选 %lu 个", (unsigned long)apps.count];
}

- (void)fireStepHaptic {
    [self.sliderHaptics selectionChanged];
    [self.sliderHaptics prepare];
}

static float FTRoundedDuration(UISlider *slider) {
    float value = MAX(FTMinSliderValue, MIN(FTMaxSliderValue, slider.value));
    return roundf(value * 10.0f) / 10.0f;
}

static float FTRoundedFrequency(UISlider *slider, float minimum, float maximum) {
    float value = MAX(minimum, MIN(maximum, slider.value));
    return roundf(value * 2.0f) / 2.0f;
}

static NSInteger FTRoundedNotifyCount(UISlider *slider) {
    float value = MAX(FTMinNotifyCount, MIN(FTMaxNotifyCount, slider.value));
    return (NSInteger)roundf(value);
}

- (void)pluginChanged:(UISwitch *)sender {
    FTConfigSetObject(@"pluginEnabled", @(sender.isOn));
    [self updateCardAppearance];
    FTPostSettingsChanged();
}

- (void)enabledChanged:(UISwitch *)sender {
    if (sender.isOn && self.strobeSwitch.isOn) {
        self.strobeSwitch.on = NO;
        FTConfigSetObject(@"strobeEnabled", @(NO));
    }
    FTConfigSetObject(@"enabled", @(sender.isOn));
    [self updateCardAppearance];
    FTPostSettingsChanged();
}

- (void)strobeChanged:(UISwitch *)sender {
    if (sender.isOn && self.enabledSwitch.isOn) {
        self.enabledSwitch.on = NO;
        FTConfigSetObject(@"enabled", @(NO));
    }
    FTConfigSetObject(@"strobeEnabled", @(sender.isOn));
    [self updateCardAppearance];
    FTPostSettingsChanged();
}

- (void)notifyChanged:(UISwitch *)sender {
    FTConfigSetObject(@"notifyEnabled", @(sender.isOn));
    FTPostSettingsChanged();
}

- (void)notifyOnlyChanged:(UISwitch *)sender {
    FTConfigSetObject(@"notifyOnlySelectedApps", @(sender.isOn));
    FTPostSettingsChanged();
}

- (void)freqSliderChanged:(UISlider *)slider {
    float frequency = FTRoundedFrequency(slider, FTMinStrobeFrequency, FTMaxStrobeFrequency);
    slider.value = frequency;
    self.freqValueLabel.text = [NSString stringWithFormat:@"%.1f Hz", frequency];
    if (fabsf(frequency - self.lastFreqValue) >= 0.01f) {
        self.lastFreqValue = frequency;
        [self fireStepHaptic];
    }
    FTConfigSetObject(@"strobeFrequency", @(frequency));
    FTPostSettingsChanged();
}

- (void)notifyFreqSliderChanged:(UISlider *)slider {
    float frequency = FTRoundedFrequency(slider, FTMinNotifyFrequency, FTMaxNotifyFrequency);
    slider.value = frequency;
    self.notifyFreqValueLabel.text = [NSString stringWithFormat:@"%.1f Hz", frequency];
    if (fabsf(frequency - self.lastNotifyFreqValue) >= 0.01f) {
        self.lastNotifyFreqValue = frequency;
        [self fireStepHaptic];
    }
    FTConfigSetObject(@"notifyFrequency", @(frequency));
    FTPostSettingsChanged();
}

- (void)notifyCountSliderChanged:(UISlider *)slider {
    NSInteger count = FTRoundedNotifyCount(slider);
    slider.value = (float)count;
    self.notifyCountValueLabel.text = [NSString stringWithFormat:@"%ld 次", (long)count];
    if (count != self.lastNotifyCount) {
        self.lastNotifyCount = count;
        [self fireStepHaptic];
    }
    FTConfigSetObject(@"notifyCount", @(count));
    FTPostSettingsChanged();
}

- (void)onSliderChanged:(UISlider *)slider {
    float seconds = FTRoundedDuration(slider);
    slider.value = seconds;
    self.onValueLabel.text = [NSString stringWithFormat:@"%.1f 秒", seconds];
    if (fabsf(seconds - self.lastOnValue) >= 0.01f) {
        self.lastOnValue = seconds;
        [self fireStepHaptic];
    }
    FTConfigSetObject(@"onDuration", @(seconds));
    FTPostSettingsChanged();
}

- (void)offSliderChanged:(UISlider *)slider {
    float seconds = FTRoundedDuration(slider);
    slider.value = seconds;
    self.offValueLabel.text = [NSString stringWithFormat:@"%.1f 秒", seconds];
    if (fabsf(seconds - self.lastOffValue) >= 0.01f) {
        self.lastOffValue = seconds;
        [self fireStepHaptic];
    }
    FTConfigSetObject(@"offDuration", @(seconds));
    FTPostSettingsChanged();
}

- (void)unlockFlashChanged:(UISwitch *)sender {
    FTConfigSetObject(@"unlockFlashEnabled", @(sender.isOn));
    FTPostSettingsChanged();
}

- (void)muteFlashChanged:(UISwitch *)sender {
    FTConfigSetObject(@"muteFlashEnabled", @(sender.isOn));
    FTPostSettingsChanged();
}

- (void)callFlashChanged:(UISwitch *)sender {
    FTConfigSetObject(@"callFlashEnabled", @(sender.isOn));
    FTPostSettingsChanged();
}

- (void)specialFreqSliderChanged:(UISlider *)slider {
    float frequency = FTRoundedFrequency(slider, FTMinNotifyFrequency, FTMaxNotifyFrequency);
    slider.value = frequency;
    self.specialFreqValueLabel.text = [NSString stringWithFormat:@"%.1f Hz", frequency];
    if (fabsf(frequency - self.lastSpecialFreqValue) >= 0.01f) {
        self.lastSpecialFreqValue = frequency;
        [self fireStepHaptic];
    }
    FTConfigSetObject(@"specialFrequency", @(frequency));
    FTPostSettingsChanged();
}

- (void)specialCountSliderChanged:(UISlider *)slider {
    NSInteger count = FTRoundedNotifyCount(slider);
    slider.value = (float)count;
    self.specialCountValueLabel.text = [NSString stringWithFormat:@"%ld 次", (long)count];
    if (count != self.lastSpecialCount) {
        self.lastSpecialCount = count;
        [self fireStepHaptic];
    }
    FTConfigSetObject(@"specialCount", @(count));
    FTPostSettingsChanged();
}

- (void)openAppPicker {
    FTAppPickerController *picker = [[FTAppPickerController alloc] init];
    __weak typeof(self) weakSelf = self;
    picker.onChange = ^{
        [weakSelf updateAppCount];
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:picker];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    nav.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
    [self presentViewController:nav animated:YES completion:nil];
}

@end

#pragma mark - App picker

@implementation FTAppPickerController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

static NSArray<NSDictionary *> *FTFallbackPresetApps(void) {
    return @[
        @{@"id": @"com.tencent.xin", @"name": @"微信"},
        @{@"id": @"com.tencent.mqq", @"name": @"QQ"},
        @{@"id": @"com.apple.MobileSMS", @"name": @"短信"},
        @{@"id": @"com.tencent.ww", @"name": @"企业微信"},
        @{@"id": @"com.laiwang.DingTalk", @"name": @"钉钉"},
        @{@"id": @"com.bytedance.ee.lark", @"name": @"飞书"},
        @{@"id": @"ph.telegra.Telegraph", @"name": @"Telegram"},
        @{@"id": @"net.whatsapp.WhatsApp", @"name": @"WhatsApp"},
        @{@"id": @"com.facebook.Messenger", @"name": @"Messenger"},
        @{@"id": @"com.burbn.instagram", @"name": @"Instagram"},
        @{@"id": @"jp.naver.line", @"name": @"LINE"}
    ];
}

- (void)loadApps {
    NSMutableArray<NSDictionary *> *apps = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];

    id stored = FTConfigObject(@"installedApps");
    if ([stored isKindOfClass:[NSArray class]]) {
        for (id item in (NSArray *)stored) {
            if (![item isKindOfClass:[NSDictionary class]]) continue;
            id bundleID = [(NSDictionary *)item objectForKey:@"id"];
            id name = [(NSDictionary *)item objectForKey:@"name"];
            if (![bundleID isKindOfClass:[NSString class]] || [(NSString *)bundleID length] == 0) continue;
            if (![name isKindOfClass:[NSString class]] || [(NSString *)name length] == 0) name = bundleID;
            if ([seen containsObject:bundleID]) continue;
            [seen addObject:bundleID];
            [apps addObject:@{@"id": bundleID, @"name": name}];
        }
    }
    if (apps.count == 0) {
        for (NSDictionary *item in FTFallbackPresetApps()) {
            if ([seen containsObject:item[@"id"]]) continue;
            [seen addObject:item[@"id"]];
            [apps addObject:item];
        }
    }
    for (NSString *bundleID in self.selectedIDs) {
        if ([seen containsObject:bundleID]) continue;
        [seen addObject:bundleID];
        [apps addObject:@{@"id": bundleID, @"name": bundleID}];
    }
    [apps sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];
    }];
    self.apps = apps;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"指定 App";
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
    self.tableView.backgroundColor = [UIColor colorWithRed:0.93 green:0.965 blue:1.0 alpha:1.0];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;

    self.selectedIDs = [NSMutableSet setWithArray:FTConfigNotifyApps()];
    [self loadApps];

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"完成"
                                                                              style:UIBarButtonItemStyleDone
                                                                             target:self
                                                                             action:@selector(doneTapped)];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"清空"
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(clearTapped)];
    self.navigationController.navigationBar.tintColor = FTAccentBlue();

    self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0.0, 0.0, 320.0, 44.0)];
    self.searchBar.searchBarStyle = UISearchBarStyleMinimal;
    self.searchBar.placeholder = @"搜索 App 名称或 Bundle ID";
    self.searchBar.delegate = self;
    self.tableView.tableHeaderView = self.searchBar;

    [self applyFilter];
    [self updateFooter];
}

- (void)applyFilter {
    NSString *query = [self.searchBar.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].lowercaseString;
    if (query.length == 0) {
        self.filteredApps = [self.apps mutableCopy];
    } else {
        NSMutableArray *result = [NSMutableArray array];
        for (NSDictionary *item in self.apps) {
            NSString *name = [item[@"name"] lowercaseString];
            NSString *bundleID = [item[@"id"] lowercaseString];
            if ([name containsString:query] || [bundleID containsString:query]) {
                [result addObject:item];
            }
        }
        self.filteredApps = result;
    }
    [self.tableView reloadData];
}

- (void)updateFooter {
    NSString *text = @"列表由 SpringBoard 自动生成（安装新 App 后请 Respring 更新）。勾选后，需要同时开启「仅指定 App」，才会只对这些 App 的通知闪烁。";
    UIFont *font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightRegular];
    CGFloat tableWidth = self.tableView.bounds.size.width;
    if (tableWidth <= 0.0) tableWidth = UIScreen.mainScreen.bounds.size.width;
    CGSize maxSize = CGSizeMake(MAX(280.0, tableWidth - 40.0), CGFLOAT_MAX);
    CGSize textSize = [text boundingRectWithSize:maxSize
                                        options:NSStringDrawingUsesLineFragmentOrigin
                                     attributes:@{NSFontAttributeName: font}
                                        context:nil].size;
    UIView *container = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, maxSize.width + 40.0, textSize.height + 30.0)];
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(20.0, 14.0, maxSize.width, textSize.height)];
    label.font = font;
    label.textColor = FTTextSecondary();
    label.numberOfLines = 0;
    label.text = text;
    [container addSubview:label];
    self.tableView.tableFooterView = container;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 1;
    return (NSInteger)self.filteredApps.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 1) return @"选择需要触发手电筒闪烁的 App";
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"FTActionCell"];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"FTActionCell"];
        }
        cell.textLabel.text = @"＋ 手动添加 Bundle ID…";
        cell.textLabel.textColor = FTAccentBlue();
        cell.textLabel.font = [UIFont systemFontOfSize:16.0 weight:UIFontWeightMedium];
        cell.accessoryType = UITableViewCellAccessoryNone;
        return cell;
    }

    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"FTAppCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"FTAppCell"];
    }
    NSDictionary *item = self.filteredApps[(NSUInteger)indexPath.row];
    cell.textLabel.text = item[@"name"];
    cell.textLabel.textColor = FTTextPrimary();
    cell.textLabel.font = [UIFont systemFontOfSize:16.0 weight:UIFontWeightMedium];
    cell.detailTextLabel.text = item[@"id"];
    cell.detailTextLabel.textColor = FTTextSecondary();
    cell.detailTextLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightRegular];
    cell.accessoryType = [self.selectedIDs containsObject:item[@"id"]] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    cell.tintColor = FTAccentBlue();
    return cell;
}

- (void)saveSelection {
    NSArray<NSString *> *sorted = [self.selectedIDs.allObjects sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [a caseInsensitiveCompare:b];
    }];
    FTConfigSetObject(@"notifyApps", sorted);
    FTPostSettingsChanged();
    if (self.onChange) self.onChange();
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) {
        [self showAddBundleIDAlert];
        return;
    }
    NSDictionary *item = self.filteredApps[(NSUInteger)indexPath.row];
    NSString *bundleID = item[@"id"];
    if ([self.selectedIDs containsObject:bundleID]) {
        [self.selectedIDs removeObject:bundleID];
    } else {
        [self.selectedIDs addObject:bundleID];
    }
    [self.tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
    [self saveSelection];
}

- (void)showAddBundleIDAlert {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"手动添加 Bundle ID"
                                                                   message:@"输入 App 的 Bundle Identifier（例如 com.tencent.xin）"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.placeholder = @"com.example.app";
        textField.autocapitalizationType = UITextAutocapitalizationTypeNone;
        textField.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"添加" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        FTAppPickerController *strongSelf = weakSelf;
        if (!strongSelf) return;
        NSString *bundleID = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (bundleID.length == 0) return;
        BOOL exists = NO;
        for (NSDictionary *item in strongSelf.apps) {
            if ([item[@"id"] caseInsensitiveCompare:bundleID] == NSOrderedSame) { exists = YES; break; }
        }
        if (!exists) {
            NSMutableArray *apps = [strongSelf.apps mutableCopy];
            [apps addObject:@{@"id": bundleID, @"name": bundleID}];
            [apps sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
                return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];
            }];
            strongSelf.apps = apps;
        }
        [strongSelf.selectedIDs addObject:bundleID];
        [strongSelf applyFilter];
        [strongSelf saveSelection];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    [self applyFilter];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
}

- (void)clearTapped {
    [self.selectedIDs removeAllObjects];
    [self.tableView reloadData];
    [self saveSelection];
}

- (void)doneTapped {
    if (self.onChange) self.onChange();
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
