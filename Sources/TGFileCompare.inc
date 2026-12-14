// Strict, read-only comparison. An empty patch means equal only on exit 0.
static NSError *TGCompareError(NSString *message) {
    return [NSError errorWithDomain:@"TeaGit.FileCompare" code:1 userInfo:@{NSLocalizedDescriptionKey:message}];
}
static NSString *TGLocalPatch(NSString *left, NSString *right, NSError **error) {
    for (NSString *path in @[left,right]) {
        NSDictionary *attrs=[NSFileManager.defaultManager attributesOfItemAtPath:path error:error];
        if (!attrs) return nil;
        if (![attrs[NSFileType] isEqual:NSFileTypeRegular] || [attrs fileSize]>8*1024*1024) {
            *error=TGCompareError(@"请选择不超过 8 MiB 的普通文件。"); return nil;
        }
        NSData *data=[NSData dataWithContentsOfFile:path options:0 error:error];
        if (!data) return nil;
        if ((data.length && memchr(data.bytes,0,data.length)) || ![[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]) {
            *error=TGCompareError(@"仅支持 UTF-8 文本，不支持二进制文件。"); return nil;
        }
    }
    NSTask *task=[NSTask new]; task.executableURL=[NSURL fileURLWithPath:@"/usr/bin/diff"];
    task.arguments=@[@"-u",@"--",left,right]; task.environment=@{@"LC_ALL":@"C"};
    NSPipe *pipe=[NSPipe pipe]; task.standardOutput=pipe; task.standardError=[NSFileHandle fileHandleWithNullDevice];
    if (![task launchAndReturnError:error]) return nil;
    NSData *output=[pipe.fileHandleForReading readDataToEndOfFile]; [task waitUntilExit];
    if (task.terminationStatus==0) return @"";
    if (task.terminationStatus!=1) { *error=TGCompareError(@"无法完成比较，请检查文件是否仍可读取。"); return nil; }
    NSString *patch=[[NSString alloc] initWithData:output encoding:NSUTF8StringEncoding];
    if (!patch || [patch rangeOfString:@"\n@@ -"].location==NSNotFound) { *error=TGCompareError(@"文件不同，但无法生成文本差异。"); return nil; }
    if (output.length>2*1024*1024 || [patch componentsSeparatedByString:@"\n"].count>8000) { *error=TGCompareError(@"文件不同，但差异过大，无法预览。"); return nil; }
    return patch;
}

@interface TGFileCompareController : TGRevisionBrowser
@end
@implementation TGFileCompareController
- (void)reloadFiles {} // No repository query in the superclass initializer.
- (void)layoutInterface {
    [super layoutInterface];
    if (self.detail.superview!=self.root) return;
    self.detail.frame=NSMakeRect(0,0,self.root.bounds.size.width,MAX(100,self.root.bounds.size.height-94)); [self layoutDetail];
}
- (instancetype)initWithLeft:(NSString *)left right:(NSString *)right patch:(NSString *)patch {
    if (!(self=[super initWithService:nil revision:left other:right])) return nil;
    self.split.delegate=nil; self.split.hidden=YES; [self.detail removeFromSuperview]; [self.root addSubview:self.detail]; [self layoutInterface];
    self.window.title=@"TeaGit 实验版 · 文件对比"; self.titleLabel.stringValue=@"本地文件对比";
    self.subtitleLabel.stringValue=@"只读 · UTF-8 · 保留空白和缩进差异";
    self.fileTitle.stringValue=[NSString stringWithFormat:@"%@ → %@",left.lastPathComponent,right.lastPathComponent];
    self.filePath.stringValue=self.filePath.toolTip=[NSString stringWithFormat:@"%@ → %@",left,right];
    self.leftHeading.stringValue=self.leftHeading.toolTip=[@"修改前 · " stringByAppendingString:left];
    self.rightHeading.stringValue=self.rightHeading.toolTip=[@"修改后 · " stringByAppendingString:right];
    self.pathButton.title=@"重新选择"; self.pathButton.target=NSApp.delegate; self.pathButton.action=@selector(compareTwoFiles:);
    self.patchText=patch; self.patchRows=TGParseDiff(patch); self.summaryLabel.stringValue=patch.length?@"检测到文本变化":@"两个文件相同";
    if (patch.length) { self.emptyLabel.hidden=YES; [self displayDiff]; } else { [self showMessage:@"两个文件内容一致。"]; }
    self.pathButton.enabled=YES; return self;
}
@end
@implementation TGAppDelegate (StandaloneFileCompare)
- (void)compareTwoFiles:(id)sender {
    (void)sender; NSMutableArray *paths=[NSMutableArray array];
    for (NSString *prompt in @[@"选择修改前的文件（左侧）",@"选择修改后的文件（右侧）"]) {
        NSOpenPanel *panel=[NSOpenPanel openPanel]; panel.message=prompt; panel.canChooseDirectories=NO;
        if ([panel runModal]!=NSModalResponseOK) return; [paths addObject:panel.URL.path];
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        NSError *error=nil; NSString *patch=TGLocalPatch(paths[0],paths[1],&error);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!patch) { [[NSAlert alertWithError:error] runModal]; return; }
            TGFileCompareController *controller=[[TGFileCompareController alloc] initWithLeft:paths[0] right:paths[1] patch:patch];
            if (!self.graphBrowsers) self.graphBrowsers=[NSMutableArray array]; [self.graphBrowsers addObject:controller];
            controller.window.delegate=self; [controller showWindow:nil];
        });
    });
}
@end
