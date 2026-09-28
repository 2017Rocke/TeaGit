// A presentation model of Git's unified patch. No repository state is changed.
typedef NS_ENUM(NSInteger, TGDiffKind) { TGDiffContext, TGDiffRemoved, TGDiffAdded, TGDiffHunk, TGDiffNote };
static const CGFloat TGDiffRowHeight=22;
static const CGFloat TGDiffTopInset=12;
@interface TGDiffRow : NSObject
@property(nonatomic) TGDiffKind kind;
@property(nonatomic, copy) NSString *oldText;
@property(nonatomic, copy) NSString *updatedText;
@property(nonatomic) NSInteger oldNumber;
@property(nonatomic) NSInteger newNumber;
@property(nonatomic) BOOL removed;
@property(nonatomic) BOOL added;
@end
@implementation TGDiffRow
@end

static NSArray<TGDiffRow *> *TGParseDiff(NSString *patch) {
    NSMutableArray *rows=[NSMutableArray array];BOOL inHunk=NO;NSInteger oldLine=0,newLine=0;
    NSRegularExpression *header=[NSRegularExpression regularExpressionWithPattern:@"^@@ -(\\d+)(?:,\\d+)? \\+(\\d+)(?:,\\d+)? @@(.*)$" options:0 error:nil];
    for(NSString *line in [patch componentsSeparatedByString:@"\n"]) {
        NSTextCheckingResult *match=[header firstMatchInString:line options:0 range:NSMakeRange(0,line.length)];
        if(match) {
            oldLine=[[line substringWithRange:[match rangeAtIndex:1]] integerValue];newLine=[[line substringWithRange:[match rangeAtIndex:2]] integerValue];inHunk=YES;
            TGDiffRow *row=[TGDiffRow new];row.kind=TGDiffHunk;row.oldText=row.updatedText=line;[rows addObject:row];continue;
        }
        if(!inHunk || !line.length) continue;
        TGDiffRow *row=[TGDiffRow new];unichar sign=[line characterAtIndex:0];NSString *text=[line substringFromIndex:1];
        if(sign==' ') {row.oldText=row.updatedText=text;row.oldNumber=oldLine++;row.newNumber=newLine++;}
        else if(sign=='-') {row.kind=TGDiffRemoved;row.removed=YES;row.oldText=text;row.oldNumber=oldLine++;}
        else if(sign=='+') {row.kind=TGDiffAdded;row.added=YES;row.updatedText=text;row.newNumber=newLine++;}
        else if(sign=='\\') {row.kind=TGDiffNote;row.oldText=row.updatedText=@"文件末尾没有换行";}
        else continue;
        [rows addObject:row];
    }
    return rows;
}
static NSArray<TGDiffRow *> *TGPairDiffRows(NSArray<TGDiffRow *> *lines) {
    NSMutableArray *paired=[NSMutableArray array];
    for(NSUInteger i=0;i<lines.count;) {
        TGDiffRow *line=lines[i];
        if(line.kind!=TGDiffRemoved && line.kind!=TGDiffAdded) {[paired addObject:line];i++;continue;}
        NSMutableArray *removed=[NSMutableArray array],*added=[NSMutableArray array];
        while(i<lines.count && (lines[i].kind==TGDiffRemoved || lines[i].kind==TGDiffAdded)) {
            TGDiffRow *next=lines[i++];[(next.kind==TGDiffRemoved?removed:added) addObject:next];
        }
        for(NSUInteger n=0;n<MAX(removed.count,added.count);n++) {
            TGDiffRow *a=n<removed.count?removed[n]:nil,*b=n<added.count?added[n]:nil,*row=[TGDiffRow new];
            row.kind=a?TGDiffRemoved:TGDiffAdded;row.oldText=a.oldText;row.updatedText=b.updatedText;row.oldNumber=a.oldNumber;row.newNumber=b.newNumber;row.removed=a!=nil;row.added=b!=nil;[paired addObject:row];
        }
    }
    return paired;
}
static NSRange TGChangedRange(NSString *text,NSString *other) {
    NSUInteger prefix=0,limit=MIN(text.length,other.length);
    while(prefix<limit && [text characterAtIndex:prefix]==[other characterAtIndex:prefix]) prefix++;
    NSUInteger end=text.length,otherEnd=other.length;
    while(end>prefix && otherEnd>prefix && [text characterAtIndex:end-1]==[other characterAtIndex:otherEnd-1]) {end--;otherEnd--;}
    return NSMakeRange(prefix,end-prefix);
}
static NSColor *TGDiffColor(NSString *name,NSUInteger light,NSUInteger dark) {
    return [NSColor colorWithName:name dynamicProvider:^NSColor *(NSAppearance *appearance) {
        BOOL night=[[appearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua,NSAppearanceNameDarkAqua]] isEqual:NSAppearanceNameDarkAqua];NSUInteger rgb=night?dark:light;
        return [NSColor colorWithSRGBRed:((rgb>>16)&255)/255.0 green:((rgb>>8)&255)/255.0 blue:(rgb&255)/255.0 alpha:1];
    }];
}
static NSColor *TGDiffGreen(void) {return TGDiffColor(@"TeaGit.Diff.Green",0x247a43,0x73d19c);}
static NSColor *TGDiffRed(void) {return TGDiffColor(@"TeaGit.Diff.Red",0xbc3947,0xff9199);}

static NSColor *TGDiffTint(TGDiffRow *row,NSInteger side,BOOL unified) {
    if(row.kind==TGDiffHunk) return [NSColor.systemBlueColor colorWithAlphaComponent:0.07];
    if(row.kind==TGDiffNote) return [NSColor.secondaryLabelColor colorWithAlphaComponent:0.045];
    if(row.removed && (unified || side==0)) return [TGDiffRed() colorWithAlphaComponent:0.09];
    if(row.added && (unified || side==1)) return [TGDiffGreen() colorWithAlphaComponent:0.11];
    if(!unified && !(side==0?row.oldText:row.updatedText)) return [NSColor.secondaryLabelColor colorWithAlphaComponent:0.055];
    return nil;
}
// Fixed line height and no wrapping make both panes share identical vertical geometry.
@interface TGDiffTextView : NSTextView
@property(nonatomic, weak) NSView *lineNumberView;
@property(nonatomic, copy) NSArray<TGDiffRow *> *rows;
@property(nonatomic) NSInteger side;
@property(nonatomic) BOOL unified;
- (void)presentRows:(NSArray<TGDiffRow *> *)rows side:(NSInteger)side unified:(BOOL)unified;
- (void)fitDocument;
@end
@implementation TGDiffTextView
- (instancetype)initWithFrame:(NSRect)frame {
    if(!(self=[super initWithFrame:frame])) return nil;
    self.editable=NO;self.richText=NO;self.automaticLinkDetectionEnabled=NO;self.usesFindBar=YES;self.incrementalSearchingEnabled=YES;
    self.font=[NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightRegular];self.textColor=NSColor.labelColor;self.backgroundColor=NSColor.textBackgroundColor;
    self.textContainerInset=NSMakeSize(12,TGDiffTopInset);self.textContainer.lineFragmentPadding=0;
    self.textContainer.widthTracksTextView=NO;self.textContainer.containerSize=NSMakeSize(1000000,CGFLOAT_MAX);
    self.horizontallyResizable=YES;self.verticallyResizable=YES;self.maxSize=NSMakeSize(CGFLOAT_MAX,CGFLOAT_MAX);
    return self;
}
- (void)fitDocument {
    [self.layoutManager ensureLayoutForTextContainer:self.textContainer];NSRect used=[self.layoutManager usedRectForTextContainer:self.textContainer];
    NSSize viewport=self.enclosingScrollView.contentSize;
    self.minSize=NSMakeSize(viewport.width,viewport.height);
    [self setFrameSize:NSMakeSize(MAX(viewport.width,ceil(used.size.width)+32),MAX(viewport.height,MAX(used.size.height,self.rows.count*TGDiffRowHeight)+24))];
    [self setNeedsDisplay:YES];[self.lineNumberView setNeedsDisplay:YES];
}
- (void)presentRows:(NSArray<TGDiffRow *> *)rows side:(NSInteger)side unified:(BOOL)unified {
    self.rows=rows;self.side=side;self.unified=unified;
    NSMutableParagraphStyle *paragraph=[NSMutableParagraphStyle new];paragraph.minimumLineHeight=TGDiffRowHeight;paragraph.maximumLineHeight=TGDiffRowHeight;paragraph.lineBreakMode=NSLineBreakByClipping;paragraph.tabStops=@[];paragraph.defaultTabInterval=28.9;
    NSMutableAttributedString *result=[NSMutableAttributedString new];
    static NSRegularExpression *tokens;static dispatch_once_t once;
    dispatch_once(&once,^{tokens=[NSRegularExpression regularExpressionWithPattern:@"(//.*$|#[^!].*$|/\\*.*?\\*/)|(?:\"(?:\\\\.|[^\"\\\\])*\"|'(?:\\\\.|[^'\\\\])*')|\\b(?:public|private|protected|class|interface|static|final|const|let|var|func|function|return|if|else|for|while|new|true|false|null|nil|void|int|double|import|package|export|async|await|def|self|throw|throws|try|catch|switch|case|struct|enum|extends|implements)\\b|\\b[0-9]+(?:\\.[0-9]+)?\\b" options:0 error:nil];});
    for(TGDiffRow *row in rows) {
        NSString *code=unified?(row.updatedText?:row.oldText?:@""):(side==0?row.oldText:row.updatedText);code=code?:@"";
        // CR and Unicode line separators are rendered visibly; they must not create extra visual rows.
        code=[[[code stringByReplacingOccurrencesOfString:@"\r" withString:@"␍"] stringByReplacingOccurrencesOfString:@"\u2028" withString:@"↵"] stringByReplacingOccurrencesOfString:@"\u2029" withString:@"↵"];
        NSDictionary *base=@{NSFontAttributeName:self.font,NSForegroundColorAttributeName:NSColor.labelColor,NSParagraphStyleAttributeName:paragraph};
        NSMutableAttributedString *line=[[NSMutableAttributedString alloc] initWithString:[code stringByAppendingString:@"\n"] attributes:base];
        if(row.kind==TGDiffHunk || row.kind==TGDiffNote) [line addAttribute:NSForegroundColorAttributeName value:row.kind==TGDiffHunk?NSColor.secondaryLabelColor:NSColor.tertiaryLabelColor range:NSMakeRange(0,line.length)];
        else if(code.length<8000) {
            for(NSTextCheckingResult *m in [tokens matchesInString:code options:0 range:NSMakeRange(0,code.length)]) {
                NSString *word=[code substringWithRange:m.range];NSColor *color=[word hasPrefix:@"//"]||[word hasPrefix:@"#"]||[word hasPrefix:@"/*"]?NSColor.secondaryLabelColor:[word hasPrefix:@"\""]||[word hasPrefix:@"'"]?TGDiffColor(@"TeaGit.Diff.String",0x98622e,0xd8b17a):TGDiffColor(@"TeaGit.Diff.Keyword",0x8151a8,0xcba5ee);
                [line addAttribute:NSForegroundColorAttributeName value:color range:m.range];
            }
            if(!unified && row.removed && row.added) {
                NSString *original=side==0?row.oldText:row.updatedText,*other=side==0?row.updatedText:row.oldText;
                NSRange changed=TGChangedRange(original,other);
                if(changed.length && NSMaxRange(changed)<=code.length) [line addAttribute:NSBackgroundColorAttributeName value:[(side==0?TGDiffRed():TGDiffGreen()) colorWithAlphaComponent:0.20] range:changed];
            }
        }
        [result appendAttributedString:line];
    }
    [self.textStorage setAttributedString:result];[self fitDocument];NSScrollView *scroll=self.enclosingScrollView;[scroll.contentView scrollToPoint:NSMakePoint(-scroll.contentInsets.left,-scroll.contentInsets.top)];[scroll reflectScrolledClipView:scroll.contentView];
}
- (void)drawViewBackgroundInRect:(NSRect)rect {
    [super drawViewBackgroundInRect:rect];
    NSInteger first=MAX(0,floor((NSMinY(rect)-TGDiffTopInset)/TGDiffRowHeight)),last=MIN((NSInteger)self.rows.count,ceil((NSMaxY(rect)-TGDiffTopInset)/TGDiffRowHeight));
    for(NSInteger i=first;i<last;i++) {
        NSColor *color=TGDiffTint(self.rows[i],self.side,self.unified);if(!color) continue;
        [color setFill];NSRectFillUsingOperation(NSMakeRect(0,TGDiffTopInset+i*TGDiffRowHeight,self.bounds.size.width,TGDiffRowHeight),NSCompositingOperationSourceOver);
    }
}
@end
@interface TGDiffRuler : NSView
@property(nonatomic, weak) TGDiffTextView *codeView;
@end
@implementation TGDiffRuler
- (BOOL)isFlipped {return YES;}
- (void)drawRect:(NSRect)rect {
    (void)rect;[NSColor.windowBackgroundColor setFill];NSRectFill(self.bounds);
    TGDiffTextView *view=self.codeView;NSRect visible=view.visibleRect;
    NSInteger first=MAX(0,floor((visible.origin.y-TGDiffTopInset)/TGDiffRowHeight)),last=MIN((NSInteger)view.rows.count,ceil((NSMaxY(visible)-TGDiffTopInset)/TGDiffRowHeight)+1);
    NSDictionary *attrs=@{NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:10 weight:NSFontWeightRegular],NSForegroundColorAttributeName:NSColor.secondaryLabelColor};
    for(NSInteger i=first;i<last;i++) {
        TGDiffRow *row=view.rows[i];CGFloat y=[self convertPoint:NSMakePoint(0,TGDiffTopInset+i*TGDiffRowHeight) fromView:view].y;
        NSColor *tint=TGDiffTint(row,view.side,view.unified);if(tint){[tint setFill];NSRectFillUsingOperation(NSMakeRect(0,y,self.bounds.size.width,TGDiffRowHeight),NSCompositingOperationSourceOver);}
        NSArray *numbers=view.unified?@[@(row.oldNumber),@(row.newNumber)]:@[@(view.side==0?row.oldNumber:row.newNumber)];
        for(NSUInteger col=0;col<numbers.count;col++) if([numbers[col] integerValue]>0) {
            NSString *text=[numbers[col] stringValue];CGFloat right=view.unified?(col+1)*37:self.bounds.size.width-18;
            [text drawAtPoint:NSMakePoint(right-[text sizeWithAttributes:attrs].width,y+4) withAttributes:attrs];
        }
        NSString *sign=row.kind==TGDiffHunk?@"⋯":row.removed && (view.unified||view.side==0)?@"−":row.added && (view.unified||view.side==1)?@"+":@"";
        [sign drawAtPoint:NSMakePoint(self.bounds.size.width-12,y+3) withAttributes:attrs];
    }
    [NSColor.separatorColor setFill];NSRectFill(NSMakeRect(self.bounds.size.width-1,0,1,self.bounds.size.height));
}
@end

@interface TGDiffContainer : NSView
@property(nonatomic, copy) void (^onResize)(void);
@end
@implementation TGDiffContainer
- (void)resizeSubviewsWithOldSize:(NSSize)oldSize {[super resizeSubviewsWithOldSize:oldSize];if(self.onResize) self.onResize();}
- (void)drawRect:(NSRect)dirty {(void)dirty;[NSColor.windowBackgroundColor setFill];NSRectFill(self.bounds);}
@end

static NSTextField *TGDiffLabel(NSString *text,CGFloat size,NSFontWeight weight) {
    NSTextField *label=[NSTextField labelWithString:text];label.font=[NSFont systemFontOfSize:size weight:weight];label.lineBreakMode=NSLineBreakByTruncatingMiddle;return label;
}
static NSColor *TGFileStatusColor(NSString *status) {
    if([status hasPrefix:@"A"]) return TGDiffGreen();
    if([status hasPrefix:@"D"]) return TGDiffRed();
    return TGDiffColor(@"TeaGit.Diff.Modified",0xa47120,0xe6b75f);
}
@interface TGDiffFileCell : NSTableCellView
@property(nonatomic, strong) NSTextField *pathLabel;
@property(nonatomic, strong) NSTextField *statusLabel;
@property(nonatomic, strong) NSTextField *statsLabel;
@property(nonatomic, copy) NSString *status;
@end
@implementation TGDiffFileCell
- (void)resizeSubviewsWithOldSize:(NSSize)oldSize {
    [super resizeSubviewsWithOldSize:oldSize];CGFloat w=self.bounds.size.width;
    self.textField.frame=NSMakeRect(36,28,MAX(40,w-122),19);self.pathLabel.frame=NSMakeRect(36,9,MAX(40,w-54),17);
    self.statsLabel.frame=NSMakeRect(MAX(80,w-80),29,62,16);
}
- (void)setBackgroundStyle:(NSBackgroundStyle)style {
    [super setBackgroundStyle:style];BOOL selected=style==NSBackgroundStyleEmphasized;
    self.textField.textColor=selected?NSColor.alternateSelectedControlTextColor:NSColor.labelColor;
    self.pathLabel.textColor=selected?[NSColor.alternateSelectedControlTextColor colorWithAlphaComponent:0.8]:NSColor.secondaryLabelColor;
    self.statusLabel.textColor=selected?NSColor.alternateSelectedControlTextColor:TGFileStatusColor(self.status);
    self.statsLabel.textColor=selected?NSColor.alternateSelectedControlTextColor:NSColor.secondaryLabelColor;
}
@end
