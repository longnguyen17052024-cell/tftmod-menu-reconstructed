//
//  TFTModUI_reconstructed.h
//  Best-effort partial reconstruction from tftmod.dylib (static RE)
//  NOT original source.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface TFTModPassthroughView : UIView
@end

@interface TFTModPassthroughWindow : UIWindow
@end

@interface TFTModUI : NSObject <UITextFieldDelegate, UITableViewDelegate, UITableViewDataSource>

+ (instancetype)shared;
- (void)installOverlay;

// Window / roots
@property(nonatomic, strong) TFTModPassthroughWindow *window;
@property(nonatomic, strong) UIView *root;

// Floating icon / float bar
@property(nonatomic, strong) UIButton *icon;
@property(nonatomic, strong) UIView *floatBar;
@property(nonatomic, strong) UIView *floatDot;
@property(nonatomic, strong) UIButton *floatAssistBtn;
@property(nonatomic, strong) UIButton *floatSuggestBtn;
@property(nonatomic, strong) UIButton *floatRollBtn;
@property(nonatomic, strong) UIButton *floatLvlBtn;
@property(nonatomic, strong) UIButton *floatMenuBtn;
@property(nonatomic, strong) UIButton *floatFoldBtn;
@property(nonatomic, assign) BOOL floatCompact;
@property(nonatomic, strong) CAGradientLayer *floatGrad;
@property(nonatomic, strong) UIView *floatHintBubble; // 'Gợi ý nổi cạnh nút Menu'

// Panel / header
@property(nonatomic, strong) UIView *panel;
@property(nonatomic, strong) UIView *panelHeader;
@property(nonatomic, strong) UIView *panelFootSep;
@property(nonatomic, strong) CAGradientLayer *panelBgGrad;
@property(nonatomic, strong) CAGradientLayer *panelTopGlow;
@property(nonatomic, strong) UIButton *panelCloseBtn;
@property(nonatomic, strong) UIButton *panelMiniRestoreBtn;
@property(nonatomic, strong) UIButton *headerFloatBtn;
@property(nonatomic, strong) UISegmentedControl *tabs; // Manual / Comp / Skin only
@property(nonatomic, strong) NSArray<UIView *> *pages;

// Status/log
@property(nonatomic, strong) UILabel *statusLabel;
@property(nonatomic, strong) NSMutableArray<NSString *> *log;

// Manual page + Assist settings moved here
@property(nonatomic, strong) UISegmentedControl *modeSeg; // ONLY Assist / Manual
@property(nonatomic, strong) UISegmentedControl *floorSeg;
@property(nonatomic, strong) UISegmentedControl *styleSeg;
@property(nonatomic, strong) UISegmentedControl *levelSeg;
@property(nonatomic, strong) UILabel *manualEcon;
@property(nonatomic, strong) UILabel *manualHunt;
@property(nonatomic, strong) UILabel *manualStatus;
@property(nonatomic, strong) UIButton *btnPick;
@property(nonatomic, strong) UIButton *btnHunt;
@property(nonatomic, strong) UIButton *btnSellJunk;
@property(nonatomic, strong) UIButton *btnStop;
@property(nonatomic, strong) UIButton *btnLevel;

@property(nonatomic, strong) NSTimer *imguiTimer;
@property(nonatomic, strong) NSTimer *aluneTimer;
@property(nonatomic, strong) UIView *glView;
@property(nonatomic, assign) BOOL glReady;
@property(nonatomic, strong) NSArray<UIButton *> *assistBtns; // 4 buttons, tags 0..3
@property(nonatomic, strong) UISwitch *assistItemsSwitch;
@property(nonatomic, strong) UISwitch *assistSellSwitch;
@property(nonatomic, strong) UISwitch *assistBoardSwitch;
@property(nonatomic, strong) UISwitch *assistLootSwitch;

// Comp page
@property(nonatomic, strong) UISegmentedControl *compSeg;
@property(nonatomic, strong) UIButton *autoCompBtn;
@property(nonatomic, strong) UILabel *compInfo;
@property(nonatomic, strong) UIScrollView *compScroll;
@property(nonatomic, strong) NSMutableDictionary *customComp;

// Skin page
@property(nonatomic, strong) UISegmentedControl *skinKindSeg;
@property(nonatomic, strong) UITextField *skinSearch;
@property(nonatomic, strong) UIButton *skinClearBtn;
@property(nonatomic, strong) UILabel *skinInfo;
@property(nonatomic, strong) UITableView *skinTable;
@property(nonatomic, strong) NSArray<NSDictionary *> *skinRows;
@property(nonatomic, strong) NSString *skinChosen;
@property(nonatomic, assign) BOOL skinApplying;

@end

NS_ASSUME_NONNULL_END
