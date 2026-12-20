#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <math.h>
#import "FTConfig.h"

static const float FTMinSliderValue = 0.1f;
static const float FTMaxSliderValue = 3.0f;
static const float FTDefaultSliderValue = 0.8f;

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

static UIButton *FTMakeButton(NSString *title) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button setTitle:title forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    button.contentEdgeInsets = UIEdgeInsetsMake(0, 14, 0, 14);
    button.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    button.layer.cornerRadius = 10.0;
    [button.heightAnchor constraintEqualToConstant:46.0].active = YES;
    return button;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"柔光手电筒";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;

    UIScrollView *scrollView = [UIScrollView new];
    scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    scrollView.alwaysBounceVertical = YES;
    [self.view addSubview:scrollView];

    UIStackView *stack = [UIStackView new];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 10.0;
    [scrollView addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scrollView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.trailingAnchor constant:-20],
        [stack.topAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.topAnchor constant:24],
        [stack.bottomAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.bottomAnchor constant:-28],
        [stack.widthAnchor constraintEqualToAnchor:scrollView.frameLayoutGuide.widthAnchor constant:-40]
    ]];

    UILabel *titleLabel = FTMakeLabel(@"柔光手电筒", [UIFont preferredFontForTextStyle:UIFontTextStyleLargeTitle], UIColor.labelColor);
    titleLabel.numberOfLines = 0;
    [stack addArrangedSubview:titleLabel];

    UILabel *subtitle = FTMakeLabel(@"打开手电筒时缓慢变亮，关闭时缓慢熄灭。渐亮、渐暗速度可分别调节。",
                                     [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline], UIColor.secondaryLabelColor);
    subtitle.numberOfLines = 0;
    [stack setCustomSpacing:6 afterView:titleLabel];
    [stack addArrangedSubview:subtitle];

    // Enable switch
    UIStackView *toggleRow = [[UIStackView alloc] init];
    toggleRow.axis = UILayoutConstraintAxisHorizontal;
    toggleRow.alignment = UIStackViewAlignmentCenter;
    toggleRow.spacing = 12.0;
    UILabel *toggleLabel = FTMakeLabel(@"启用缓亮缓灭", [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline], UIColor.labelColor);
    toggleLabel.numberOfLines = 0;
    [toggleLabel setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    self.enabledSwitch = [UISwitch new];
    self.enabledSwitch.onTintColor = UIColor.systemOrangeColor;
    [self.enabledSwitch addTarget:self action:@selector(enabledChanged:) forControlEvents:UIControlEventValueChanged];
    [toggleRow addArrangedSubview:toggleLabel];
    [toggleRow addArrangedSubview:self.enabledSwitch];
    [stack setCustomSpacing:22 afterView:subtitle];
    [stack addArrangedSubview:toggleRow];
    UILabel *toggleHint = FTMakeLabel(@"关闭后恢复系统原来的瞬间开关。", [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.secondaryLabelColor);
    toggleHint.numberOfLines = 0;
    [stack addArrangedSubview:toggleHint];

    // Fade-in duration
    UILabel *onTitle = FTMakeLabel(@"渐亮时长", [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline], UIColor.labelColor);
    [stack setCustomSpacing:22 afterView:toggleHint];
    [stack addArrangedSubview:onTitle];
    self.onValueLabel = FTMakeLabel(@"当前：0.8 秒", [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline], UIColor.secondaryLabelColor);
    [stack addArrangedSubview:self.onValueLabel];
    self.onSlider = [UISlider new];
    self.onSlider.minimumValue = FTMinSliderValue;
    self.onSlider.maximumValue = FTMaxSliderValue;
    self.onSlider.continuous = YES;
    [self.onSlider addTarget:self action:@selector(onSliderChanged:) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:self.onSlider];
    UILabel *onHint = FTMakeLabel(@"从熄灭到最亮（0 → 100% 亮度）的完整用时，0.1–3.0 秒。数值越大，亮得越慢。",
                                   [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.secondaryLabelColor);
    onHint.numberOfLines = 0;
    [stack addArrangedSubview:onHint];

    // Fade-out duration
    UILabel *offTitle = FTMakeLabel(@"渐暗时长", [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline], UIColor.labelColor);
    [stack setCustomSpacing:22 afterView:onHint];
    [stack addArrangedSubview:offTitle];
    self.offValueLabel = FTMakeLabel(@"当前：0.8 秒", [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline], UIColor.secondaryLabelColor);
    [stack addArrangedSubview:self.offValueLabel];
    self.offSlider = [UISlider new];
    self.offSlider.minimumValue = FTMinSliderValue;
    self.offSlider.maximumValue = FTMaxSliderValue;
    self.offSlider.continuous = YES;
    [self.offSlider addTarget:self action:@selector(offSliderChanged:) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:self.offSlider];
    UILabel *offHint = FTMakeLabel(@"从最亮到熄灭（100% → 0 亮度）的完整用时，0.1–3.0 秒。数值越大，灭得越慢。",
                                   [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.secondaryLabelColor);
    offHint.numberOfLines = 0;
    [stack addArrangedSubview:offHint];

    // Reset
    UIButton *resetButton = FTMakeButton(@"恢复默认设置");
    [resetButton addTarget:self action:@selector(resetSettings) forControlEvents:UIControlEventTouchUpInside];
    [stack setCustomSpacing:24 afterView:offHint];
    [stack addArrangedSubview:resetButton];

    UILabel *footer = FTMakeLabel(@"设置即时生效，无需 Respring。\n支持 iOS 15–17.3.1，无根 / 隐根通用。\n适用于控制中心、锁屏手电筒按钮、Siri、快捷指令、背部轻点等系统手电筒入口。",
                                  [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.secondaryLabelColor);
    footer.numberOfLines = 0;
    footer.textAlignment = NSTextAlignmentCenter;
    [stack setCustomSpacing:18 afterView:resetButton];
    [stack addArrangedSubview:footer];

    [self reloadSettings];
}

- (void)reloadSettings {
    self.enabledSwitch.on = FTConfigEnabled();

    float onDuration = (float)FTConfigOnDuration();
    self.onSlider.value = onDuration;
    [self updateValueLabel:self.onValueLabel seconds:onDuration];

    float offDuration = (float)FTConfigOffDuration();
    self.offSlider.value = offDuration;
    [self updateValueLabel:self.offValueLabel seconds:offDuration];
}

- (void)updateValueLabel:(UILabel *)label seconds:(float)seconds {
    label.text = [NSString stringWithFormat:@"当前：%.1f 秒", seconds];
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
    [self updateValueLabel:self.onValueLabel seconds:seconds];
    FTConfigSetObject(@"onDuration", @(seconds));
}

- (void)offSliderChanged:(UISlider *)slider {
    float seconds = FTRoundedSliderValue(slider);
    slider.value = seconds;
    [self updateValueLabel:self.offValueLabel seconds:seconds];
    FTConfigSetObject(@"offDuration", @(seconds));
}

- (void)resetSettings {
    FTConfigSetObject(@"enabled", @(YES));
    FTConfigSetObject(@"onDuration", @(FTDefaultSliderValue));
    FTConfigSetObject(@"offDuration", @(FTDefaultSliderValue));
    [self reloadSettings];
}

@end
