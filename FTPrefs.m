#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <math.h>
#import "FTConfig.h"

static const float FTMinSliderValue = 0.1f;
static const float FTMaxSliderValue = 3.0f;
static const float FTDefaultSliderValue = 0.8f;

static UIColor *FTAccentColor(void) {
    // Cool indigo-blue, matched to the default icon palette (A).
    return [UIColor colorWithRed:0.40 green:0.50 blue:1.00 alpha:1.0];
}

@interface FTPreferencesController : UIViewController
@property(nonatomic, strong) UISwitch *enabledSwitch;
@property(nonatomic, strong) UILabel *onValueLabel;
@property(nonatomic, strong) UISlider *onSlider;
@property(nonatomic, strong) UILabel *offValueLabel;
@property(nonatomic, strong) UISlider *offSlider;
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
}

static UILabel *FTMakeLabel(NSString *text, UIFont *font, UIColor *color) {
    UILabel *label = [UILabel new];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.text = text;
    label.font = font;
    label.textColor = color;
    return label;
}

static UIView *FTMakeCard(void) {
    UIView *card = [UIView new];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    card.layer.cornerRadius = 16.0;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    return card;
}

static UIView *FTMakeDivider(void) {
    UIView *line = [UIView new];
    line.translatesAutoresizingMaskIntoConstraints = NO;
    line.backgroundColor = UIColor.separatorColor;
    [line.heightAnchor constraintEqualToConstant:1.0 / UIScreen.mainScreen.scale].active = YES;
    return line;
}

static UIStackView *FTMakeHorizontalRow(void) {
    UIStackView *row = [[UIStackView alloc] init];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 12.0;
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
    [NSLayoutConstraint activateConstraints:@[
        [content.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16.0],
        [content.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16.0],
        [content.topAnchor constraintEqualToAnchor:card.topAnchor constant:16.0],
        [content.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-16.0]
    ]];
    return card;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"柔光手电筒";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;

    UIScrollView *scrollView = [UIScrollView new];
    scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    scrollView.alwaysBounceVertical = YES;
    scrollView.showsVerticalScrollIndicator = NO;
    [self.view addSubview:scrollView];

    UIStackView *stack = FTMakeVerticalStack(16.0);
    [scrollView addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scrollView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.leadingAnchor constant:20.0],
        [stack.trailingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.trailingAnchor constant:-20.0],
        [stack.topAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.topAnchor constant:18.0],
        [stack.bottomAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.bottomAnchor constant:-28.0],
        [stack.widthAnchor constraintEqualToAnchor:scrollView.frameLayoutGuide.widthAnchor constant:-40.0]
    ]];

    // MARK: Centered hero header
    UIStackView *hero = FTMakeVerticalStack(6.0);
    hero.alignment = UIStackViewAlignmentCenter;

    UIImage *heroImage = FTLoadHeroImage();
    if (heroImage) {
        UIImageView *iconView = [[UIImageView alloc] initWithImage:heroImage];
        iconView.translatesAutoresizingMaskIntoConstraints = NO;
        iconView.contentMode = UIViewContentModeScaleAspectFit;
        iconView.layer.shadowColor = FTAccentColor().CGColor;
        iconView.layer.shadowOpacity = 0.38;
        iconView.layer.shadowRadius = 18.0;
        iconView.layer.shadowOffset = CGSizeMake(0.0, 6.0);
        iconView.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 112, 112) cornerRadius: 25].CGPath;
        [NSLayoutConstraint activateConstraints:@[
            [iconView.widthAnchor constraintEqualToConstant:112.0],
            [iconView.heightAnchor constraintEqualToConstant:112.0]
        ]];
        [hero addArrangedSubview:iconView];
        [hero setCustomSpacing:12.0 afterView:iconView];
    }

    UILabel *titleLabel = FTMakeLabel(@"柔光手电筒", [UIFont systemFontOfSize:26.0 weight:UIFontWeightBold], UIColor.labelColor);
    titleLabel.textAlignment = NSTextAlignmentCenter;
    [hero addArrangedSubview:titleLabel];

    UILabel *subtitle = FTMakeLabel(@"让系统手电筒缓慢亮起、缓慢熄灭", [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline], UIColor.secondaryLabelColor);
    subtitle.textAlignment = NSTextAlignmentCenter;
    subtitle.numberOfLines = 0;
    [hero addArrangedSubview:subtitle];

    NSBundle *selfBundle = [NSBundle bundleForClass:[self class]];
    NSString *version = selfBundle.infoDictionary[@"CFBundleShortVersionString"] ?: @"1.1.0";
    UILabel *meta = FTMakeLabel([NSString stringWithFormat:@"作者：Ntonia   版本：%@", version],
                                [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.tertiaryLabelColor);
    meta.textAlignment = NSTextAlignmentCenter;
    [hero setCustomSpacing:8.0 afterView:subtitle];
    [hero addArrangedSubview:meta];

    [stack addArrangedSubview:hero];
    [stack setCustomSpacing:22.0 afterView:hero];

    // MARK: Card 1 — master switch
    UIStackView *toggleContent = FTMakeVerticalStack(8.0);
    UIStackView *toggleRow = FTMakeHorizontalRow();
    UIStackView *toggleText = FTMakeVerticalStack(2.0);
    UILabel *toggleTitle = FTMakeLabel(@"启用缓亮缓灭", [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline], UIColor.labelColor);
    UILabel *toggleSub = FTMakeLabel(@"关闭后恢复系统原来的瞬间开关", [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.secondaryLabelColor);
    toggleSub.numberOfLines = 0;
    [toggleText addArrangedSubview:toggleTitle];
    [toggleText addArrangedSubview:toggleSub];
    self.enabledSwitch = [UISwitch new];
    self.enabledSwitch.onTintColor = FTAccentColor();
    [self.enabledSwitch addTarget:self action:@selector(enabledChanged:) forControlEvents:UIControlEventValueChanged];
    [self.enabledSwitch setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.enabledSwitch setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [toggleRow addArrangedSubview:toggleText];
    [toggleRow addArrangedSubview:self.enabledSwitch];
    [toggleContent addArrangedSubview:toggleRow];
    [stack addArrangedSubview:[self cardWithContent:toggleContent]];

    // MARK: Card 2 — fade durations
    UIStackView *durationContent = FTMakeVerticalStack(10.0);

    UILabel *durationTitle = FTMakeLabel(@"渐变速率", [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline], UIColor.labelColor);
    UILabel *durationSub = FTMakeLabel(@"0.1–3.0 秒，数值越大变化越慢", [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.secondaryLabelColor);
    [durationContent addArrangedSubview:durationTitle];
    [durationContent addArrangedSubview:durationSub];
    [durationContent setCustomSpacing:4.0 afterView:durationTitle];

    // Fade-in
    UIStackView *onHeader = FTMakeHorizontalRow();
    UILabel *onTitle = FTMakeLabel(@"渐亮时长", [UIFont preferredFontForTextStyle:UIFontTextStyleBody], UIColor.labelColor);
    [onTitle setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    self.onValueLabel = FTMakeLabel(@"0.8 秒", [UIFont monospacedDigitSystemFontOfSize:16.0 weight:UIFontWeightSemibold], FTAccentColor());
    self.onValueLabel.textAlignment = NSTextAlignmentRight;
    [self.onValueLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.onValueLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [onHeader addArrangedSubview:onTitle];
    [onHeader addArrangedSubview:self.onValueLabel];
    [durationContent addArrangedSubview:onHeader];
    [durationContent setCustomSpacing:2.0 afterView:onHeader];

    self.onSlider = [UISlider new];
    self.onSlider.minimumValue = FTMinSliderValue;
    self.onSlider.maximumValue = FTMaxSliderValue;
    self.onSlider.continuous = YES;
    self.onSlider.minimumTrackTintColor = FTAccentColor();
    [self.onSlider addTarget:self action:@selector(onSliderChanged:) forControlEvents:UIControlEventValueChanged];
    [durationContent addArrangedSubview:self.onSlider];

    UILabel *onHint = FTMakeLabel(@"0 → 100% 亮度的完整用时", [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1], UIColor.secondaryLabelColor);
    [durationContent addArrangedSubview:onHint];

    [durationContent setCustomSpacing:12.0 afterView:onHint];
    [durationContent addArrangedSubview:FTMakeDivider()];
    [durationContent setCustomSpacing:12.0 afterView:durationContent.arrangedSubviews.lastObject];

    // Fade-out
    UIStackView *offHeader = FTMakeHorizontalRow();
    UILabel *offTitle = FTMakeLabel(@"渐暗时长", [UIFont preferredFontForTextStyle:UIFontTextStyleBody], UIColor.labelColor);
    [offTitle setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    self.offValueLabel = FTMakeLabel(@"0.8 秒", [UIFont monospacedDigitSystemFontOfSize:16.0 weight:UIFontWeightSemibold], FTAccentColor());
    self.offValueLabel.textAlignment = NSTextAlignmentRight;
    [self.offValueLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.offValueLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [offHeader addArrangedSubview:offTitle];
    [offHeader addArrangedSubview:self.offValueLabel];
    [durationContent addArrangedSubview:offHeader];
    [durationContent setCustomSpacing:2.0 afterView:offHeader];

    self.offSlider = [UISlider new];
    self.offSlider.minimumValue = FTMinSliderValue;
    self.offSlider.maximumValue = FTMaxSliderValue;
    self.offSlider.continuous = YES;
    self.offSlider.minimumTrackTintColor = FTAccentColor();
    [self.offSlider addTarget:self action:@selector(offSliderChanged:) forControlEvents:UIControlEventValueChanged];
    [durationContent addArrangedSubview:self.offSlider];

    UILabel *offHint = FTMakeLabel(@"100% → 0 亮度的完整用时", [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1], UIColor.secondaryLabelColor);
    [durationContent addArrangedSubview:offHint];

    [stack addArrangedSubview:[self cardWithContent:durationContent]];

    // MARK: Card 3 — reset
    UIButton *resetButton = [UIButton buttonWithType:UIButtonTypeSystem];
    resetButton.translatesAutoresizingMaskIntoConstraints = NO;
    [resetButton setTitle:@"恢复默认设置" forState:UIControlStateNormal];
    resetButton.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    [resetButton setTitleColor:FTAccentColor() forState:UIControlStateNormal];
    [resetButton addTarget:self action:@selector(resetSettings) forControlEvents:UIControlEventTouchUpInside];
    [resetButton.heightAnchor constraintEqualToConstant:24.0].active = YES;
    UIStackView *resetContent = FTMakeVerticalStack(0.0);
    [resetContent addArrangedSubview:resetButton];
    [stack addArrangedSubview:[self cardWithContent:resetContent]];
    [stack setCustomSpacing:12.0 afterView:stack.arrangedSubviews.lastObject];

    // MARK: Footer
    UILabel *footer = FTMakeLabel(@"设置即时生效，无需 Respring。\n适用于控制中心、锁屏手电筒按钮、背部轻点等系统手电筒入口。\n兼容 iOS 15–17.3.1，无根 / 隐根通用。",
                                  [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.secondaryLabelColor);
    footer.numberOfLines = 0;
    footer.textAlignment = NSTextAlignmentCenter;
    [stack addArrangedSubview:footer];

    [self reloadSettings];
}

- (void)reloadSettings {
    self.enabledSwitch.on = FTConfigEnabled();

    float onDuration = (float)FTConfigOnDuration();
    self.onSlider.value = onDuration;
    self.onValueLabel.text = [NSString stringWithFormat:@"%.1f 秒", onDuration];

    float offDuration = (float)FTConfigOffDuration();
    self.offSlider.value = offDuration;
    self.offValueLabel.text = [NSString stringWithFormat:@"%.1f 秒", offDuration];
}

static float FTRoundedSliderValue(UISlider *slider) {
    float value = MAX(FTMinSliderValue, MIN(FTMaxSliderValue, slider.value));
    return roundf(value * 10.0f) / 10.0f;
}

- (void)enabledChanged:(UISwitch *)sender {
    FTConfigSetObject(@"enabled", @(sender.isOn));
}

- (void)onSliderChanged:(UISlider *)slider {
    float seconds = FTRoundedSliderValue(slider);
    slider.value = seconds;
    self.onValueLabel.text = [NSString stringWithFormat:@"%.1f 秒", seconds];
    FTConfigSetObject(@"onDuration", @(seconds));
}

- (void)offSliderChanged:(UISlider *)slider {
    float seconds = FTRoundedSliderValue(slider);
    slider.value = seconds;
    self.offValueLabel.text = [NSString stringWithFormat:@"%.1f 秒", seconds];
    FTConfigSetObject(@"offDuration", @(seconds));
}

- (void)resetSettings {
    FTConfigSetObject(@"enabled", @(YES));
    FTConfigSetObject(@"onDuration", @(FTDefaultSliderValue));
    FTConfigSetObject(@"offDuration", @(FTDefaultSliderValue));
    [self reloadSettings];
}

@end
