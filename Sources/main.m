#import <Cocoa/Cocoa.h>
#import "TGGraphLayout.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

// TeaGit is a small, native macOS Git graph viewer.  The first version keeps
// the Git integration deliberately simple: it talks to the user's installed
// git executable, while the graph and comparison UI remain native AppKit.

typedef NS_ENUM(NSInteger, TGRefKind) {
    TGRefKindLocal = 0,
    TGRefKindRemote = 1,
    TGRefKindTag = 2,
    TGRefKindOther = 3,
};

@interface TGRef : NSObject
@property(nonatomic, copy) NSString *name;
@property(nonatomic, copy) NSString *fullName;
@property(nonatomic, copy) NSString *objectOID;
@property(nonatomic) BOOL supplemental;
@property(nonatomic, copy) NSString *oid;
@property(nonatomic, assign) TGRefKind kind;
@property(nonatomic, strong) NSNumber *commitTimestamp;
@end

@implementation TGRef
@end

@interface TGCommit : NSObject
@property(nonatomic, copy) NSString *oid;
@property(nonatomic, copy) NSString *shortOID;
@property(nonatomic, copy) NSString *subject;
@property(nonatomic, copy) NSString *author;
@property(nonatomic, copy) NSString *authorEmail;
@property(nonatomic, copy) NSString *message;
@property(nonatomic, copy) NSString *date;
@property(nonatomic, strong) NSNumber *commitTimestamp;
@property(nonatomic, copy) NSArray<NSString *> *parents;
@property(nonatomic, copy) NSArray<TGRef *> *refs;
@property(nonatomic, assign) NSInteger row;
@property(nonatomic, assign) NSInteger lane;
@end

@implementation TGCommit
@end

@interface TGGraphModel : NSObject
@property(nonatomic, copy) NSArray<TGCommit *> *commits;
@property(nonatomic, copy) NSArray<TGCommit *> *inputOrder;
@property(nonatomic, strong) TGGraphModel *overviewModel;
@property(nonatomic, assign) BOOL decorationOverview;
@property(nonatomic, copy) NSArray<TGRef *> *refs;
@property(nonatomic, copy) NSDictionary<NSString *, TGCommit *> *commitByOID;
@property(nonatomic, copy) NSString *repoRoot;
@property(nonatomic, copy) NSString *currentRefName;
@property(nonatomic, copy) NSString *currentOID;
@property(nonatomic, readonly) NSNumber *latestCommitTimestamp;
@property(nonatomic, readonly) NSNumber *latestRefTimestamp;
@end

@implementation TGGraphModel
- (NSNumber *)latestCommitTimestamp {
    NSNumber *latest = nil;
    for (TGCommit *commit in self.commits) {
        if (commit.commitTimestamp && (!latest || [commit.commitTimestamp compare:latest] == NSOrderedDescending)) latest = commit.commitTimestamp;
    }
    return latest;
}
- (NSNumber *)latestRefTimestamp {
    NSNumber *latest = nil;
    for (TGRef *ref in self.refs) {
        if (ref.kind<=TGRefKindRemote && ref.commitTimestamp && (!latest || [ref.commitTimestamp compare:latest] == NSOrderedDescending)) latest = ref.commitTimestamp;
    }
    return latest;
}
@end

static NSNumber *TGParseTimestamp(NSString *value) {
    NSScanner *scanner = [NSScanner scannerWithString:value ?: @""];
    long long timestamp;
    return [scanner scanLongLong:&timestamp] && scanner.isAtEnd ? @(timestamp) : nil;
}

static NSString *TGCommitDate(NSNumber *timestamp) {
    if (!timestamp) return @"时间未知";
    static NSDateFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        formatter = [[NSDateFormatter alloc] init];
        formatter.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.timeZone = [NSTimeZone localTimeZone];
        formatter.dateFormat = @"yyyy-MM-dd HH:mm:ss";
    });
    return [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:timestamp.doubleValue]];
}

static NSComparisonResult TGCompareTimestamps(NSNumber *a, NSNumber *b) {
    if (!a || !b) return a ? NSOrderedAscending : b ? NSOrderedDescending : NSOrderedSame;
    return [b compare:a]; // Newest first, using absolute commit time, not formatted text.
}

static NSArray<TGRef *> *TGNewestFirstRefs(NSArray<TGRef *> *refs) {
    return [refs sortedArrayUsingComparator:^NSComparisonResult(TGRef *a, TGRef *b) {
        NSComparisonResult result = TGCompareTimestamps(a.commitTimestamp, b.commitTimestamp);
        if (result != NSOrderedSame) return result;
        if (a.kind != b.kind) return a.kind < b.kind ? NSOrderedAscending : NSOrderedDescending;
        return [a.name compare:b.name];
    }];
}

// Newest eligible commit first: a parent becomes eligible only after all its
// loaded children. This preserves ancestry even with skewed commit clocks.
static NSArray<TGCommit *> *TGNewestFirstCommits(NSArray<TGCommit *> *commits,
                                               NSDictionary<NSString *, TGCommit *> *byOID) {
    NSMutableDictionary<NSString *, NSNumber *> *remainingChildren = [NSMutableDictionary dictionary];
    for (TGCommit *commit in commits) {
        for (NSString *parent in commit.parents) {
            if (byOID[parent]) remainingChildren[parent] = @([remainingChildren[parent] unsignedIntegerValue] + 1);
        }
    }
    NSMutableArray<TGCommit *> *ready = [NSMutableArray array];
    for (TGCommit *commit in commits) if ([remainingChildren[commit.oid] unsignedIntegerValue] == 0) [ready addObject:commit];
    NSMutableArray<TGCommit *> *ordered = [NSMutableArray arrayWithCapacity:commits.count];
    while (ready.count) {
        [ready sortUsingComparator:^NSComparisonResult(TGCommit *a, TGCommit *b) {
            NSComparisonResult result = TGCompareTimestamps(a.commitTimestamp, b.commitTimestamp);
            return result == NSOrderedSame ? [a.oid compare:b.oid] : result;
        }];
        TGCommit *commit = ready.firstObject;
        [ready removeObjectAtIndex:0];
        [ordered addObject:commit];
        for (NSString *parent in commit.parents) {
            if (!byOID[parent]) continue;
            NSUInteger count = [remainingChildren[parent] unsignedIntegerValue] - 1;
            remainingChildren[parent] = @(count);
            if (count == 0) [ready addObject:byOID[parent]];
        }
    }
    return ordered.count == commits.count ? ordered : commits;
}

@interface TGComparison : NSObject
@property(nonatomic, copy) NSString *summary;
@property(nonatomic, copy) NSString *detail;
@property(nonatomic, strong) NSColor *color;
@end

@implementation TGComparison
@end

@interface TGGraphOptions : NSObject <NSCopying>
@property(nonatomic) BOOL showTags;
@property(nonatomic) BOOL showBranchings;
@property(nonatomic) NSInteger scope; // 0 all refs, 1 local branches, 2 HEAD
@property(nonatomic, copy) NSString *fromRefs;
@property(nonatomic, copy) NSString *toRefs;
@end
@implementation TGGraphOptions
- (instancetype)init { if ((self=[super init])) { _showTags=YES; _fromRefs=@"";_toRefs=@""; } return self; }
- (id)copyWithZone:(NSZone *)zone { TGGraphOptions *o=[TGGraphOptions new];o.showTags=self.showTags;o.showBranchings=self.showBranchings;o.scope=self.scope;o.fromRefs=self.fromRefs;o.toRefs=self.toRefs;return o; }
@end

@interface TGRepositoryService : NSObject
@property(nonatomic, strong) TGGraphOptions *graphOptions;
@property(nonatomic, copy, readonly) NSString *repoPath;
- (instancetype)initWithPath:(NSString *)path;
- (TGGraphModel *)loadModelWithError:(NSError **)error;
- (TGComparison *)compareRef:(NSString *)left withRef:(NSString *)right error:(NSError **)error;
@end

@implementation TGRepositoryService

- (instancetype)initWithPath:(NSString *)path {
    self = [super init];
    if (self) {
        _repoPath = [path copy];
        _graphOptions=[TGGraphOptions new];
    }
    return self;
}

- (NSString *)runGit:(NSArray<NSString *> *)arguments
               code:(int *)exitCode
              error:(NSError **)error {
    NSTask *task = [[NSTask alloc] init];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/git"];
    task.arguments = arguments;
    task.currentDirectoryURL = [NSURL fileURLWithPath:self.repoPath isDirectory:YES];

    NSPipe *outPipe = [NSPipe pipe];
    NSPipe *errPipe = [NSPipe pipe];
    task.standardOutput = outPipe;
    task.standardError = errPipe;

    @try {
        BOOL launched = [task launchAndReturnError:error];
        if (!launched) {
            if (exitCode) *exitCode = -1;
            return nil;
        }

        // Drain stdout and stderr while Git is running. Waiting for the task
        // before reading the pipes deadlocks on large repositories once a
        // pipe's buffer fills (the symptom is a permanent "Loading…" UI).
        __block NSData *data = nil;
        __block NSData *errData = nil;
        dispatch_group_t readers = dispatch_group_create();
        dispatch_group_async(readers, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            data = [[outPipe fileHandleForReading] readDataToEndOfFile];
        });
        dispatch_group_async(readers, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            errData = [[errPipe fileHandleForReading] readDataToEndOfFile];
        });
        [task waitUntilExit];
        dispatch_group_wait(readers, DISPATCH_TIME_FOREVER);

        if (exitCode) {
            *exitCode = task.terminationStatus;
        }

        NSString *output = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"";
        NSString *stderrText = [[NSString alloc] initWithData:errData encoding:NSUTF8StringEncoding] ?: @"";

        if (task.terminationStatus != 0 && error) {
            NSString *message = stderrText.length > 0 ? stderrText : @"Git command failed";
            *error = [NSError errorWithDomain:@"TeaGit.Git"
                                          code:task.terminationStatus
                                      userInfo:@{NSLocalizedDescriptionKey: [message stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]}];
        }
        return output;
    } @catch (NSException *exception) {
        if (error) {
            *error = [NSError errorWithDomain:@"TeaGit.Git"
                                          code:1
                                      userInfo:@{NSLocalizedDescriptionKey: exception.reason ?: @"Unable to start git"}];
        }
        if (exitCode) {
            *exitCode = -1;
        }
        return nil;
    }
}

- (NSString *)runGit:(NSArray<NSString *> *)arguments error:(NSError **)error {
    int code = 0;
    NSString *output = [self runGit:arguments code:&code error:error];
    return code == 0 ? output : nil;
}

- (NSArray<NSString *> *)fieldsForRecord:(NSString *)record separator:(NSString *)separator {
    return [record componentsSeparatedByString:separator];
}

// Match Git.cpp::GetSubmodulePointer: read the superproject index, including
// ours/theirs stages. These are labels only, never newly created Git refs.
- (NSArray<TGRef *> *)submodulePointers {
    NSString *superRoot=[self runGit:@[@"rev-parse",@"--show-superproject-working-tree"] error:nil];
    superRoot=[superRoot stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(!superRoot.length) return @[];
    NSString *root=[[self runGit:@[@"rev-parse",@"--show-toplevel"] error:nil] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(![root hasPrefix:[superRoot stringByAppendingString:@"/"]]) return @[];
    TGRepositoryService *superRepo=[[TGRepositoryService alloc] initWithPath:superRoot];
    NSString *path=[root substringFromIndex:superRoot.length+1];
    NSString *text=[superRepo runGit:@[@"ls-files",@"--stage",@"-z",@"--",[@":(literal)" stringByAppendingString:path]] error:nil];
    BOOL rebase=NO;
    for(NSString *name in @[@"rebase-merge",@"rebase-apply"]) {
        NSString *dir=[[superRepo runGit:@[@"rev-parse",@"--path-format=absolute",@"--git-path",name] error:nil] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        rebase|=dir.length && [NSFileManager.defaultManager fileExistsAtPath:dir];
    }
    NSMutableArray *refs=[NSMutableArray array];
    for(NSString *record in [text componentsSeparatedByString:@"\0"]) {
        NSRange tab=[record rangeOfString:@"\t"];if(tab.location==NSNotFound) continue;
        NSArray *fields=[[record substringToIndex:tab.location] componentsSeparatedByString:@" "];
        if(fields.count!=3 || ![fields[0] isEqual:@"160000"] || ![[record substringFromIndex:tab.location+1] isEqual:path]) continue;
        NSInteger stage=[fields[2] integerValue];if(stage==1) continue;
        TGRef *ref=[TGRef new];ref.kind=TGRefKindOther;ref.supplemental=YES;ref.oid=fields[1];
        ref.name=stage==0?@"super-project-pointer":stage==2?(rebase?@"super-project-rebase-head":@"super-project-head"):(rebase?@"super-project-head":@"super-project-merge-head");
        [refs addObject:ref];
    }
    return refs;
}

- (TGGraphModel *)loadModelWithError:(NSError **)error {
    NSError *rootError = nil;
    NSString *root = [self runGit:@[@"rev-parse", @"--show-toplevel"] error:&rootError];
    if (!root) {
        NSString *bare=[self runGit:@[@"rev-parse",@"--is-bare-repository"] error:nil];
        if ([[bare stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] isEqual:@"true"])
            root=[self runGit:@[@"rev-parse",@"--absolute-git-dir"] error:&rootError];
        if (!root) { if (error) *error=rootError;return nil; }
    }
    root = [root stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

    NSString *currentRefName = [self runGit:@[@"symbolic-ref", @"--quiet", @"HEAD"] error:nil];
    currentRefName = [currentRefName stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([currentRefName hasPrefix:@"refs/heads/"]) currentRefName=[currentRefName substringFromIndex:11];
    NSString *currentOID = [self runGit:@[@"rev-parse", @"--verify", @"HEAD"] error:nil];
    currentOID = [currentOID stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

    // for-each-ref uses %09 for a literal tab. Its formatter does not
    // interpret the %x1f form used by git log, so refs use tab/newline fields.
    NSString *refFormat = @"--format=%(refname)%09%(refname:short)%09%(objectname)%09%(committerdate:unix)%09%(objecttype)%09%(*objectname)%09%(*committerdate:unix)%09%(*objecttype)";
    NSString *refText = [self runGit:@[@"for-each-ref", refFormat] error:error];
    if (!refText) return nil;

    NSMutableArray<TGRef *> *refs = [NSMutableArray array];
    for (NSString *record in [refText componentsSeparatedByString:@"\n"]) {
        if (record.length == 0) continue;
        NSArray<NSString *> *parts = [record componentsSeparatedByString:@"\t"];
        if (parts.count < 4 || parts[1].length == 0 || parts[2].length == 0) continue;
        TGRef *ref = [[TGRef alloc] init];
        ref.fullName=parts[0];ref.name=parts[1];ref.oid=parts[2];ref.objectOID=parts[2];
        ref.kind=[parts[0] hasPrefix:@"refs/heads/"]?TGRefKindLocal:[parts[0] hasPrefix:@"refs/remotes/"]?TGRefKindRemote:[parts[0] hasPrefix:@"refs/tags/"]?TGRefKindTag:TGRefKindOther;
        if(ref.kind==TGRefKindLocal) ref.name=[ref.fullName substringFromIndex:11];
        else if(ref.kind==TGRefKindRemote) ref.name=[ref.fullName substringFromIndex:13];
        else if(ref.kind==TGRefKindTag) ref.name=[ref.fullName substringFromIndex:10];
        ref.commitTimestamp=TGParseTimestamp(parts[3]);
        if (parts.count>=8 && [parts[4] isEqual:@"tag"]) {
            if ([parts[7] isEqual:@"commit"]) { ref.oid=parts[5];ref.commitTimestamp=TGParseTimestamp(parts[6]); }
            else {
                int code=0;NSString *peeled=[self runGit:@[@"rev-parse",@"--verify",@"--end-of-options",[ref.fullName stringByAppendingString:@"^{commit}"]] code:&code error:nil];
                if (code) continue;
                ref.oid=[peeled stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            }
        } else if (parts.count>=5 && ![parts[4] isEqual:@"commit"]) continue;
        [refs addObject:ref];
    }
    refs = [TGNewestFirstRefs(refs) mutableCopy];

    NSString *pretty = @"--pretty=format:%H%x1f%P%x1f%an%x1f%ct%x1f%s%x1f%ae%x1f%B%x1e";
    NSString *logText = [self runGit:@[@"log", @"--no-color", @"--all", @"--topo-order", @"--date-order", @"--max-count=1200", pretty, @"--date=iso"] error:error];
    if (!logText) return nil;

    TGGraphModel *model = [self modelForLogText:logText refs:refs root:root currentRefName:currentRefName currentOID:currentOID];
    // TortoiseGit first asks Git to simplify by decoration. Compressing the
    // raw log alone keeps every historical merge and many anonymous IDs.
    // --parents is essential: Git must rewrite parents across hidden commits.
    NSMutableArray *arguments=[NSMutableArray arrayWithArray:@[@"log",@"--no-color",@"--topo-order",@"--simplify-by-decoration",@"--parents",pretty]];
    if (self.graphOptions.showBranchings) [arguments addObject:@"--sparse"];
    NSArray *toTokens=[self.graphOptions.toRefs componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    BOOL specific=self.graphOptions.scope==0 && self.graphOptions.toRefs.length;
    if (self.graphOptions.scope==2) [arguments addObject:@"HEAD"];
    else if (self.graphOptions.scope==1) [arguments addObject:@"--branches"];
    else if (!specific) [arguments addObject:@"--all"];
    for (NSUInteger direction=0;direction<2;direction++) {
        NSArray *tokens=direction==0?[self.graphOptions.fromRefs componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]:(specific?toTokens:@[]);
        for (NSString *token in tokens) if (token.length) {
            NSString *hash=[self runGit:@[@"rev-parse",@"--verify",@"--end-of-options",[token stringByAppendingString:@"^{commit}"]] error:error];
            if (!hash) return nil;
            hash=[hash stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            [arguments addObject:direction?hash:[@"^" stringByAppendingString:hash]];
        }
    }
    [arguments addObject:@"--"];
    NSString *overviewText=[self runGit:arguments error:error];
    if (!overviewText) return nil;
    model.overviewModel=[self modelForLogText:overviewText refs:refs root:root currentRefName:currentRefName currentOID:currentOID];
    TGGraphModel *overview=model.overviewModel;
    // Like TortoiseGit, keep a boundary box when a rewritten parent falls
    // outside a selected range or a shallow history.
    NSMutableArray *input=[overview.inputOrder mutableCopy],*allCommits=[overview.commits mutableCopy];
    NSMutableDictionary *allByOID=[overview.commitByOID mutableCopy];
    for (TGCommit *c in overview.inputOrder) for (NSString *parent in c.parents) if (!allByOID[parent]) {
        TGCommit *boundary=[TGCommit new];boundary.oid=parent;boundary.shortOID=[parent substringToIndex:MIN((NSUInteger)8,parent.length)];boundary.parents=@[];boundary.author=@"";boundary.date=@"范围边界";boundary.subject=@"边界提交";boundary.row=allCommits.count;
        NSMutableArray *labels=[NSMutableArray array];for(TGRef *r in refs) if([r.oid isEqual:parent]) [labels addObject:r];boundary.refs=labels;
        [input addObject:boundary];[allCommits addObject:boundary];allByOID[parent]=boundary;
    }
    overview.inputOrder=input;overview.commits=allCommits;overview.commitByOID=allByOID;
    for(TGRef *pointer in [self submodulePointers]) {
        TGCommit *commit=overview.commitByOID[pointer.oid];
        if(commit) commit.refs=[commit.refs arrayByAddingObject:pointer];
    }
    overview.decorationOverview=YES;
    if (!self.graphOptions.showTags || self.graphOptions.showBranchings) {
        NSMutableDictionary<NSString *,NSMutableArray<TGCommit *> *> *children=[NSMutableDictionary dictionary];
        for (TGCommit *c in overview.inputOrder) for (NSString *parent in c.parents) {
            if (!children[parent]) children[parent]=[NSMutableArray array];[children[parent] addObject:c];
        }
        NSMutableSet *skipped=[NSMutableSet set];
        for (TGCommit *c in overview.inputOrder) {
            BOOL labeled=NO;
            for (TGRef *ref in c.refs) if (self.graphOptions.showTags || ref.kind!=TGRefKindTag) labeled=YES;
            if (labeled || [c.oid isEqual:currentOID] || c.parents.count!=1 || children[c.oid].count!=1) continue;
            TGCommit *child=children[c.oid].firstObject;
            if (child.parents.count!=1) continue;
            NSString *parent=c.parents.firstObject;child.parents=@[parent];[skipped addObject:c.oid];
            [children[parent] removeObject:c];[children[parent] addObject:child];[children removeObjectForKey:c.oid];
        }
        NSPredicate *keep=[NSPredicate predicateWithBlock:^BOOL(TGCommit *c,NSDictionary *unused){(void)unused;return ![skipped containsObject:c.oid];}];
        overview.commits=[overview.commits filteredArrayUsingPredicate:keep];overview.inputOrder=[overview.inputOrder filteredArrayUsingPredicate:keep];
        NSMutableDictionary *byOID=[NSMutableDictionary dictionary];
        for (NSUInteger i=0;i<overview.commits.count;i++) { TGCommit *c=overview.commits[i];c.row=i;byOID[c.oid]=c; }
        overview.commitByOID=byOID;
    }
    if (!self.graphOptions.showTags) {
        NSPredicate *notTag=[NSPredicate predicateWithBlock:^BOOL(TGRef *ref,NSDictionary *unused){(void)unused;return ref.kind!=TGRefKindTag;}];
        overview.refs=[overview.refs filteredArrayUsingPredicate:notTag];
        for (TGCommit *c in overview.commits) c.refs=[c.refs filteredArrayUsingPredicate:notTag];
    }
    return model;
}

- (TGGraphModel *)modelForLogText:(NSString *)logText refs:(NSArray<TGRef *> *)refs root:(NSString *)root
                 currentRefName:(NSString *)currentRefName currentOID:(NSString *)currentOID {
    NSString *recordSep = @"\x1e";
    NSString *fieldSep = @"\x1f";
    NSMutableArray<TGCommit *> *commits = [NSMutableArray array];
    NSMutableDictionary<NSString *, TGCommit *> *byOID = [NSMutableDictionary dictionary];
    for (NSString *record in [logText componentsSeparatedByString:recordSep]) {
        // Git appends a newline after each format record. Without removing
        // it, every record after the first gets a leading newline in its OID,
        // so parent lookups fail and the graph collapses into lone dots.
        NSString *cleanRecord = [record stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (cleanRecord.length == 0) continue;
        NSArray<NSString *> *parts = [self fieldsForRecord:cleanRecord separator:fieldSep];
        if (parts.count < 5 || parts[0].length == 0) continue;
        TGCommit *commit = [[TGCommit alloc] init];
        commit.oid = parts[0];
        commit.shortOID = commit.oid.length > 8 ? [commit.oid substringToIndex:8] : commit.oid;
        commit.parents = parts[1].length > 0 ? [parts[1] componentsSeparatedByString:@" "] : @[];
        commit.author = parts[2];
        commit.commitTimestamp = TGParseTimestamp(parts[3]);
        commit.date = TGCommitDate(commit.commitTimestamp);
        commit.subject = parts[4];
        commit.authorEmail=parts.count>5?parts[5]:@"";
        commit.message=parts.count>6?[[parts subarrayWithRange:NSMakeRange(6,parts.count-6)] componentsJoinedByString:fieldSep]:parts[4];
        commit.refs = @[];
        commit.row = commits.count;
        [commits addObject:commit];
        byOID[commit.oid] = commit;
    }
    NSArray *inputOrder=[commits copy];
    commits = [TGNewestFirstCommits(commits, byOID) mutableCopy];
    for (NSUInteger i = 0; i < commits.count; i++) commits[i].row = i;

    NSMutableDictionary<NSString *, NSMutableArray<TGRef *> *> *refsByOID = [NSMutableDictionary dictionary];
    for (TGRef *ref in refs) {
        if (!refsByOID[ref.oid]) refsByOID[ref.oid] = [NSMutableArray array];
        [refsByOID[ref.oid] addObject:ref];
    }
    for (TGCommit *commit in commits) {
        commit.refs = [refsByOID[commit.oid] copy] ?: @[];
    }

    // Reserve lanes until their pending parent is reached. Never insert/remove
    // slots: shifting lanes lets a later, unrelated tip reuse an occupied X,
    // making straight edges appear to connect commits that are not parents.
    NSMutableArray *lanes = [NSMutableArray array];
    NSNull *vacant = [NSNull null];
    for (TGCommit *commit in commits) {
        NSUInteger laneIndex = [lanes indexOfObject:commit.oid];
        if (laneIndex == NSNotFound) {
            laneIndex = [lanes indexOfObject:vacant];
            if (laneIndex == NSNotFound) {
                laneIndex = lanes.count;
                [lanes addObject:vacant];
            }
        }
        commit.lane = (NSInteger)laneIndex;
        lanes[laneIndex] = vacant;

        BOOL firstParent = YES;
        for (NSString *parent in commit.parents) {
            if (![lanes containsObject:parent]) {
                NSUInteger slot = firstParent ? laneIndex : [lanes indexOfObject:vacant];
                if (slot == NSNotFound) [lanes addObject:parent];
                else lanes[slot] = parent;
            }
            firstParent = NO;
        }
    }

    TGGraphModel *model = [[TGGraphModel alloc] init];
    model.commits = commits;
    model.inputOrder = inputOrder;
    model.refs = refs;
    model.commitByOID = byOID;
    model.repoRoot = root;
    model.currentRefName = currentRefName;
    model.currentOID = currentOID;
    return model;
}

- (TGComparison *)compareRef:(NSString *)left withRef:(NSString *)right error:(NSError **)error {
    TGComparison *comparison = [[TGComparison alloc] init];
    if (!left || !right || left.length == 0 || right.length == 0) {
        comparison.summary = @"Select two branches";
        comparison.detail = @"Choose a source and target branch to see their relationship.";
        comparison.color = [NSColor secondaryLabelColor];
        return comparison;
    }

    NSString *range = [NSString stringWithFormat:@"%@...%@", left, right];
    NSString *countsText = [self runGit:@[@"rev-list", @"--left-right", @"--count", range] error:error];
    if (!countsText) return nil;
    NSArray<NSString *> *parts = [[countsText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSMutableArray<NSString *> *cleanParts = [NSMutableArray array];
    for (NSString *part in parts) if (part.length) [cleanParts addObject:part];
    NSInteger leftOnly = cleanParts.count > 0 ? cleanParts[0].integerValue : 0;
    NSInteger rightOnly = cleanParts.count > 1 ? cleanParts[1].integerValue : 0;

    if (leftOnly == 0 && rightOnly == 0) {
        comparison.summary = @"Same commit";
        comparison.detail = [NSString stringWithFormat:@"%@ and %@ point to the same history.", left, right];
        comparison.color = [NSColor systemBlueColor];
    } else if (leftOnly == 0) {
        comparison.summary = [NSString stringWithFormat:@"%@ is ahead", right];
        comparison.detail = [NSString stringWithFormat:@"%@ contains %@'s history and adds %ld commit%@.", right, left, (long)rightOnly, rightOnly == 1 ? @"" : @"s"];
        comparison.color = [NSColor systemGreenColor];
    } else if (rightOnly == 0) {
        comparison.summary = [NSString stringWithFormat:@"%@ is ahead", left];
        comparison.detail = [NSString stringWithFormat:@"%@ contains %@'s history and adds %ld commit%@.", left, right, (long)leftOnly, leftOnly == 1 ? @"" : @"s"];
        comparison.color = [NSColor systemGreenColor];
    } else {
        comparison.summary = @"Branches have diverged";
        comparison.detail = [NSString stringWithFormat:@"%@ has %ld unique commit%@; %@ has %ld unique commit%@.", left, (long)leftOnly, leftOnly == 1 ? @"" : @"s", right, (long)rightOnly, rightOnly == 1 ? @"" : @"s"];
        comparison.color = [NSColor systemOrangeColor];
    }
    return comparison;
}

@end

@protocol TGGraphCanvasDelegate <NSObject>
- (void)graphCanvasDidSelectCommit:(TGCommit *)commit;
@optional
- (void)graphCanvasDidBeginPanning;
- (NSMenu *)graphCanvasMenu;
@end

// Shared geometry keeps rendering, arrow endpoints, sizing and hit testing in sync.
static const CGFloat TGGraphTop = 40.0;
static const CGFloat TGCommitBoxWidth = 88.0;
static const CGFloat TGCommitBoxHeight = 24.0;
static const CGFloat TGGraphX = 64.0;
static const CGFloat TGLaneGap = 112.0;

static NSArray<TGRef *> *TGNodeRefs(TGCommit *commit, TGGraphModel *model) {
    return [commit.refs sortedArrayUsingComparator:^NSComparisonResult(TGRef *a, TGRef *b) {
        if(a.supplemental!=b.supplemental) return a.supplemental?NSOrderedAscending:NSOrderedDescending;
        BOOL aCurrent = a.kind == TGRefKindLocal && [a.name isEqualToString:model.currentRefName];
        BOOL bCurrent = b.kind == TGRefKindLocal && [b.name isEqualToString:model.currentRefName];
        if (aCurrent != bCurrent) return aCurrent ? NSOrderedAscending : NSOrderedDescending;
        if (a.kind != b.kind) return a.kind < b.kind ? NSOrderedAscending : NSOrderedDescending;
        return [a.name compare:b.name];
    }];
}

static const CGFloat TGRevisionLineHeight = 25.0;
static NSFont *TGRevisionFont(void) {
    return [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightRegular];
}

static NSColor *TGGraphTextColor(NSColor *background) {
    NSColor *color=[background colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    double r=color.redComponent,g=color.greenComponent,b=color.blueComponent;
    r=r<=0.03928?r/12.92:pow((r+0.055)/1.055,2.4);
    g=g<=0.03928?g/12.92:pow((g+0.055)/1.055,2.4);
    b=b<=0.03928?b/12.92:pow((b+0.055)/1.055,2.4);
    return 0.2126*r+0.7152*g+0.0722*b>0.5?NSColor.blackColor:NSColor.whiteColor;
}

static NSArray<NSString *> *TGNodeLabels(TGCommit *commit, TGGraphModel *model) {
    NSArray<NSString *> *labels = [TGNodeRefs(commit, model) valueForKey:@"name"];
    BOOL regular=NO;for(TGRef *ref in commit.refs) if(!ref.supplemental) regular=YES;
    return regular ? labels : [labels arrayByAddingObject:commit.shortOID];
}

// Uses the same native OGDF algorithms and parameters as TortoiseGit.
@interface TGRevisionLayout : NSObject
@property(nonatomic, copy) NSDictionary<NSString *, NSValue *> *nodeRects;
@property(nonatomic, copy) NSArray<TGCommit *> *visibleCommits;
@property(nonatomic, copy) NSDictionary<NSString *, NSArray<NSString *> *> *displayParents;
@property(nonatomic, copy) NSDictionary<NSString *, NSArray<NSValue *> *> *edgePaths;
@property(nonatomic, copy) NSString *errorMessage;
@property(nonatomic, assign) NSSize size;
- (instancetype)initWithModel:(TGGraphModel *)model;
- (instancetype)initWithModel:(TGGraphModel *)model contentWidth:(CGFloat)width;
@end

@implementation TGRevisionLayout
- (instancetype)initWithModel:(TGGraphModel *)model {
    return [self initWithModel:model contentWidth:900];
}

- (instancetype)initWithModel:(TGGraphModel *)model contentWidth:(CGFloat)width {
    self = [super init];
    if (!self) return nil;
    if (model.overviewModel) model = model.overviewModel;
    self.size = NSMakeSize(MAX(240, width), 240);
    self.nodeRects = @{}; self.edgePaths = @{};
    NSArray<TGCommit *> *ordered = model.decorationOverview && model.inputOrder ? model.inputOrder : TGNewestFirstCommits(model.commits, model.commitByOID);
    // TortoiseGit draws the result of --simplify-by-decoration, including
    // unnamed connectors that Git retained. Do not contract them a second time.
    // Synthetic/raw models use a structural fallback to skip linear interiors.
    NSMutableDictionary<NSString *, NSNumber *> *childCounts = [NSMutableDictionary dictionary];
    for (TGCommit *commit in ordered) for (NSString *parent in commit.parents)
        childCounts[parent] = @([childCounts[parent] unsignedIntegerValue] + 1);
    NSMutableSet<NSString *> *retained = [NSMutableSet set];
    for (TGCommit *commit in ordered) {
        if (model.decorationOverview || commit.refs.count || [commit.oid isEqual:model.currentOID] ||
            commit.parents.count != 1 || [childCounts[commit.oid] unsignedIntegerValue] != 1)
            [retained addObject:commit.oid];
    }
    NSMutableDictionary<NSString *, NSArray<NSString *> *> *frontiers = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSArray<NSString *> *> *displayParents = [NSMutableDictionary dictionary];
    for (TGCommit *commit in ordered.reverseObjectEnumerator) {
        NSMutableOrderedSet<NSString *> *parents = [NSMutableOrderedSet orderedSet];
        for (NSString *parent in commit.parents) {
            if ([retained containsObject:parent]) [parents addObject:parent];
            else [parents addObjectsFromArray:frontiers[parent] ?: @[]];
        }
        frontiers[commit.oid] = parents.array;
        if ([retained containsObject:commit.oid]) displayParents[commit.oid] = parents.array;
    }
    ordered = [ordered filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(TGCommit *commit, NSDictionary *bindings) {
        (void)bindings;
        return [retained containsObject:commit.oid];
    }]];
    NSMutableArray *nodes = [NSMutableArray array], *edges = [NSMutableArray array];
    for (TGCommit *commit in ordered) {
        NSArray<NSString *> *labels = TGNodeLabels(commit, model);
        CGFloat nodeWidth = ceil([@"88888888" sizeWithAttributes:@{NSFontAttributeName:TGRevisionFont()}].width) + 40;
        for (NSString *label in labels) {
            nodeWidth = MAX(nodeWidth, ceil([label sizeWithAttributes:@{NSFontAttributeName:TGRevisionFont()}].width) + 40);
        }
        [nodes addObject:@{@"id": commit.oid, @"width": @(nodeWidth), @"height": @(MAX(1, labels.count) * TGRevisionLineHeight)}];
        for (NSString *parent in displayParents[commit.oid]) {
            [edges addObject:@{@"id": [NSString stringWithFormat:@"%@/%@", commit.oid, parent], @"from": commit.oid, @"to": parent}];
        }
    }
    self.visibleCommits = ordered;
    self.displayParents = displayParents;
    NSString *failure = nil;
    NSDictionary *result = TGOGDFCoordinates(nodes, edges, width, &failure);
    if (!result || [result[@"nodes"] count] != nodes.count || [result[@"edges"] count] != edges.count) {
        self.errorMessage = failure ?: @"关系图数据不完整，请刷新仓库后重试。";
        return self;
    }
    NSMutableDictionary *rects = [NSMutableDictionary dictionary], *paths = [NSMutableDictionary dictionary];
    for (NSDictionary *node in result[@"nodes"]) {
        CGFloat w = [node[@"width"] doubleValue], h = [node[@"height"] doubleValue];
        rects[node[@"id"]] = [NSValue valueWithRect:NSMakeRect([node[@"x"] doubleValue] - w / 2, [node[@"y"] doubleValue] - h / 2, w, h)];
    }
    for (NSDictionary *edge in result[@"edges"]) {
        NSMutableArray *points = [NSMutableArray array];
        for (NSDictionary *point in edge[@"points"]) [points addObject:[NSValue valueWithPoint:NSMakePoint([point[@"x"] doubleValue], [point[@"y"] doubleValue])]];
        paths[edge[@"id"]] = points;
    }
    self.nodeRects = rects; self.edgePaths = paths;
    self.size = NSMakeSize(MAX(240, [result[@"width"] doubleValue]), MAX(240, [result[@"height"] doubleValue]));
    return self;
}
@end

@interface TGGraphCanvasView : NSView
@property(nonatomic, strong) TGGraphModel *sourceModel;
@property(nonatomic, copy) NSString *rememberedSelectionOID;
@property(nonatomic, strong) TGGraphModel *model;
@property(nonatomic, assign) NSInteger selectedRow;
@property(nonatomic, assign) NSInteger secondarySelectedRow;
@property(nonatomic, assign) BOOL extendingSelection;
@property(nonatomic, assign) BOOL arrowsToDescendants;
@property(nonatomic, assign) BOOL graphOnly;
@property(nonatomic, strong) TGRevisionLayout *revisionLayout;
@property(nonatomic, assign) CGFloat layoutContentWidth;
@property(nonatomic, assign) NSPoint graphOffset;
@property(nonatomic, assign) BOOL trackingPan;
@property(nonatomic, assign) BOOL draggingCanvas;
@property(nonatomic, assign) NSPoint panStartInWindow;
@property(nonatomic, assign) NSPoint panStartOrigin;
@property(nonatomic, weak) id<TGGraphCanvasDelegate> delegate;
- (void)setModel:(TGGraphModel *)model contentWidth:(CGFloat)width;
- (NSRect)revisionRectForOID:(NSString *)oid;
- (void)layoutCanvasForViewport:(NSSize)viewport;
@end

@implementation TGGraphCanvasView

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        _selectedRow = NSNotFound;
        _secondarySelectedRow = NSNotFound;
        _graphOnly = YES;
        self.wantsLayer = YES;
    }
    return self;
}

- (BOOL)isFlipped { return YES; }

- (NSArray<NSColor *> *)laneColors {
    return @[
        [NSColor colorWithCalibratedRed:0.12 green:0.45 blue:0.83 alpha:1.0],
        [NSColor colorWithCalibratedRed:0.83 green:0.27 blue:0.25 alpha:1.0],
        [NSColor colorWithCalibratedRed:0.15 green:0.61 blue:0.37 alpha:1.0],
        [NSColor colorWithCalibratedRed:0.64 green:0.36 blue:0.82 alpha:1.0],
        [NSColor colorWithCalibratedRed:0.89 green:0.53 blue:0.12 alpha:1.0],
        [NSColor colorWithCalibratedRed:0.10 green:0.61 blue:0.66 alpha:1.0],
    ];
}

- (NSColor *)colorForLane:(NSInteger)lane {
    NSArray<NSColor *> *colors = [self laneColors];
    return colors[(NSUInteger)(labs(lane) % colors.count)];
}

- (NSColor *)colorForRef:(TGRef *)ref {
    int r=224,g=224,b=224;
    if(ref.supplemental) {r=246;g=153;b=253;}
    else if(ref.kind==TGRefKindLocal) {r=0;g=195;b=0;if([ref.name isEqual:self.model.currentRefName]) {r=200;g=0;}}
    else if(ref.kind==TGRefKindRemote) {r=255;g=221;b=170;}
    else if(ref.kind==TGRefKindTag) {r=255;g=255;b=0;}
    else if([ref.fullName isEqual:@"refs/stash"]) {r=g=b=128;}
    else if([ref.fullName hasPrefix:@"refs/bisect/good"]) {r=0;g=100;b=200;}
    else if([ref.fullName hasPrefix:@"refs/bisect/bad"] || [ref.fullName hasPrefix:@"refs/bisect/skip"]) {r=255;g=b=0;}
    else if([ref.fullName hasPrefix:@"refs/notes/"]) {r=g=160;b=0;}
    return [NSColor colorWithSRGBRed:r/255.0 green:g/255.0 blue:b/255.0 alpha:1];
}

- (CGFloat)rowHeight {
    return self.graphOnly ? 52.0 : 56.0;
}

- (NSRect)boxForCommit:(TGCommit *)commit {
    return NSMakeRect(TGGraphX + commit.lane * TGLaneGap - TGCommitBoxWidth / 2.0,
                      TGGraphTop + commit.row * self.rowHeight + (self.rowHeight - TGCommitBoxHeight) / 2.0,
                      TGCommitBoxWidth, TGCommitBoxHeight);
}

- (CGFloat)refColumnX {
    NSInteger maxLane = 0;
    for (TGCommit *commit in self.model.commits) maxLane = MAX(maxLane, commit.lane);
    return TGGraphX + maxLane * TGLaneGap + TGCommitBoxWidth / 2.0 + 24.0;
}

- (CGFloat)widthForRef:(TGRef *)ref {
    BOOL current = [ref.name isEqualToString:self.model.currentRefName];
    NSFont *font = [NSFont monospacedSystemFontOfSize:11 weight:current ? NSFontWeightSemibold : NSFontWeightMedium];
    return MIN(ceil([ref.name sizeWithAttributes:@{NSFontAttributeName: font}].width) + 20.0, 300.0);
}

- (void)setModel:(TGGraphModel *)model contentWidth:(CGFloat)width {
    BOOL sourceChanged = self.sourceModel != model;
    if (sourceChanged) self.rememberedSelectionOID = nil;
    else if (self.selectedRow >= 0 && self.selectedRow < (NSInteger)self.model.commits.count)
        self.rememberedSelectionOID = self.model.commits[self.selectedRow].oid;
    self.sourceModel = model;
    if (self.graphOnly && model.overviewModel) model = model.overviewModel;
    BOOL changed = self.model != model;
    if (changed || sourceChanged) {
        TGCommit *selected = self.rememberedSelectionOID ? model.commitByOID[self.rememberedSelectionOID] : nil;
        self.selectedRow = selected ? selected.row : NSNotFound;
        self.secondarySelectedRow = NSNotFound;
    }
    self.model = model;
    [self removeAllToolTips];
    if (self.graphOnly) {
        if (changed || !self.revisionLayout || fabs(self.layoutContentWidth - width) > 0.5) {
            self.revisionLayout = [[TGRevisionLayout alloc] initWithModel:model contentWidth:width];
            self.layoutContentWidth = width;
        }
        self.graphOffset = NSZeroPoint;
        self.frame = NSMakeRect(0, 0, self.revisionLayout.size.width, self.revisionLayout.size.height);
        for (TGCommit *commit in self.revisionLayout.visibleCommits) {
            [self addToolTipRect:self.revisionLayout.nodeRects[commit.oid].rectValue owner:self userData:(void *)(intptr_t)commit.row];
        }
        [self setNeedsDisplay:YES];
        return;
    }
    self.revisionLayout = nil;
    self.graphOffset = NSZeroPoint;
    CGFloat refX = self.refColumnX;
    CGFloat requiredWidth = refX;
    for (TGCommit *commit in model.commits) {
        CGFloat rowWidth = refX;
        for (TGRef *ref in commit.refs) rowWidth += [self widthForRef:ref] + 7.0;
        requiredWidth = MAX(requiredWidth, rowWidth);
    }
    requiredWidth += self.graphOnly ? 24.0 : 560.0;
    CGFloat height = MAX(420.0, TGGraphTop * 2.0 + model.commits.count * self.rowHeight);
    self.frame = NSMakeRect(0, 0, MAX(width, requiredWidth), height);
    [self setNeedsDisplay:YES];
}

- (NSString *)view:(NSView *)view stringForToolTip:(NSToolTipTag)tag point:(NSPoint)point userData:(void *)data {
    NSInteger row = (NSInteger)(intptr_t)data;
    if (row < 0 || row >= (NSInteger)self.model.commits.count) return @"";
    TGCommit *commit = self.model.commits[row];
    return [NSString stringWithFormat:@"%@\n提交时间：%@（本机时区）\n%@\n%@%@", commit.oid, TGCommitDate(commit.commitTimestamp), [[commit.refs valueForKey:@"name"] componentsJoinedByString:@"\n"], commit.message?:commit.subject, self.graphOnly ? (self.arrowsToDescendants?@"\n箭头指向后代，连线可能跨过收起的普通提交。":@"\n箭头指向祖先，连线可能跨过收起的普通提交。") : @""];
}

- (void)drawPillWithText:(NSString *)text atX:(CGFloat)x y:(CGFloat)y color:(NSColor *)color current:(BOOL)isCurrent {
    NSDictionary *attributes = @{
        NSFontAttributeName: [NSFont monospacedSystemFontOfSize:11 weight:isCurrent ? NSFontWeightSemibold : NSFontWeightMedium],
        NSForegroundColorAttributeName: isCurrent ? [NSColor whiteColor] : [NSColor colorWithWhite:0.18 alpha:1.0],
    };
    NSSize size = [text sizeWithAttributes:attributes];
    CGFloat width = MIN(ceil(size.width) + 20.0, 300.0);
    NSRect pill = NSMakeRect(x, y - 12.0, width, 24.0);
    [color setFill];
    [[NSBezierPath bezierPathWithRoundedRect:pill xRadius:6.0 yRadius:6.0] fill];
    if (isCurrent) {
        [[NSColor colorWithCalibratedRed:0.56 green:0.0 blue:0.0 alpha:1.0] setStroke];
        NSBezierPath *border = [NSBezierPath bezierPathWithRoundedRect:pill xRadius:6.0 yRadius:6.0];
        [border setLineWidth:1.0];
        [border stroke];
    }
    [text drawInRect:NSMakeRect(pill.origin.x + 10.0, pill.origin.y + 5.0, width - 16.0, 15.0) withAttributes:attributes];
}

- (void)drawCommitBox:(TGCommit *)commit {
    NSRect rect = [self boxForCommit:commit];
    NSColor *laneColor = [self colorForLane:commit.lane];
    BOOL selected = commit.row == self.selectedRow;
    NSBezierPath *box = [NSBezierPath bezierPathWithRoundedRect:rect xRadius:6.0 yRadius:6.0];
    [[[NSColor whiteColor] blendedColorWithFraction:0.13 ofColor:laneColor] setFill];
    [box fill];
    [(selected ? [NSColor colorWithCalibratedRed:0.08 green:0.32 blue:0.70 alpha:1.0] : laneColor) setStroke];
    box.lineWidth = selected ? 2.5 : 1.0;
    [box stroke];
    NSDictionary *attributes = @{
        NSFontAttributeName: [NSFont monospacedSystemFontOfSize:11 weight:NSFontWeightMedium],
        NSForegroundColorAttributeName: [NSColor colorWithCalibratedWhite:0.16 alpha:1.0],
    };
    NSSize textSize = [commit.shortOID sizeWithAttributes:attributes];
    [commit.shortOID drawAtPoint:NSMakePoint(round(NSMidX(rect) - textSize.width / 2.0),
                                            round(NSMidY(rect) - textSize.height / 2.0))
                 withAttributes:attributes];
}

- (void)drawArrowHeadAt:(NSPoint)tip from:(NSPoint)from color:(NSColor *)color {
    CGFloat length=hypot(from.x-tip.x,from.y-tip.y);
    if (length<0.1) return;
    // RevisionGraphDlgDraw.cpp: same size 8, angle pi/8 and 3/5 inset.
    CGFloat dx=8*(from.x-tip.x)/length,dy=8*(from.y-tip.y)/length;
    CGFloat c=cos(M_PI/8),s=sin(M_PI/8);
    NSBezierPath *head=[NSBezierPath bezierPath];
    [head moveToPoint:NSMakePoint(tip.x+dx*0.6,tip.y+dy*0.6)];
    [head lineToPoint:NSMakePoint(tip.x+dx*c-dy*s,tip.y+dx*s+dy*c)];
    [head lineToPoint:tip];
    [head lineToPoint:NSMakePoint(tip.x+dx*c+dy*s,tip.y-dx*s+dy*c)];
    [head closePath];
    CGFloat zoom=self.enclosingScrollView.magnification?:1;
    head.lineWidth=MAX(2,1/zoom);[color setStroke];[head stroke];
}

- (void)drawConnectionFromRect:(NSRect)source toRect:(NSRect)target color:(NSColor *)color {
    NSPoint a = NSMakePoint(NSMidX(source), NSMidY(source));
    NSPoint b = NSMakePoint(NSMidX(target), NSMidY(target));
    CGFloat dx = b.x - a.x, dy = b.y - a.y;
    CGFloat distance = hypot(dx, dy);
    if (distance < 0.1) return;
    CGFloat t1 = MIN(fabs(dx) > 0.1 ? source.size.width / 2.0 / fabs(dx) : CGFLOAT_MAX,
                     fabs(dy) > 0.1 ? source.size.height / 2.0 / fabs(dy) : CGFLOAT_MAX);
    CGFloat t2 = MIN(fabs(dx) > 0.1 ? target.size.width / 2.0 / fabs(dx) : CGFLOAT_MAX,
                     fabs(dy) > 0.1 ? target.size.height / 2.0 / fabs(dy) : CGFLOAT_MAX);
    NSPoint start = NSMakePoint(a.x + dx * (t1 + 1.0 / distance), a.y + dy * (t1 + 1.0 / distance));
    NSPoint tip = NSMakePoint(b.x - dx * (t2 + 1.0 / distance), b.y - dy * (t2 + 1.0 / distance));
    NSBezierPath *path = [NSBezierPath bezierPath];
    [path moveToPoint:start];
    [path lineToPoint:tip];
    path.lineWidth = 1.6;
    [color setStroke];
    [path stroke];
    [self drawArrowHeadAt:tip from:start color:color];
}

- (NSRect)revisionRectForOID:(NSString *)oid {
    return NSOffsetRect(self.revisionLayout.nodeRects[oid].rectValue, self.graphOffset.x, self.graphOffset.y);
}

- (void)layoutCanvasForViewport:(NSSize)viewport {
    if (!self.graphOnly || !self.revisionLayout) return;
    self.graphOffset = NSMakePoint(viewport.width / 2, viewport.height / 2);
    self.frame = NSMakeRect(0, 0, self.revisionLayout.size.width + viewport.width,
                            MAX(self.revisionLayout.size.height + viewport.height, viewport.height * 2));
    [self removeAllToolTips];
    for (TGCommit *commit in self.revisionLayout.visibleCommits)
        [self addToolTipRect:[self revisionRectForOID:commit.oid] owner:self userData:(void *)(intptr_t)commit.row];
    [self.window invalidateCursorRectsForView:self];
    [self setNeedsDisplay:YES];
}

- (void)drawRevisionGraph:(NSRect)dirtyRect {
    if (self.revisionLayout.errorMessage) {
        [self.revisionLayout.errorMessage drawAtPoint:NSMakePoint(24, 24) withAttributes:@{NSFontAttributeName: [NSFont systemFontOfSize:13], NSForegroundColorAttributeName: NSColor.systemRedColor}];
        return;
    }
    NSDictionary<NSString *, NSValue *> *rects = self.revisionLayout.nodeRects;
    NSString *legend = self.arrowsToDescendants ? @"分支关系 · 箭头指向后代 · ⌘ 点击可选中两个节点" : @"分支关系 · 箭头指向祖先 · ⌘ 点击可选中两个节点";
    [legend drawAtPoint:NSMakePoint(24, 12) withAttributes:@{NSFontAttributeName: [NSFont systemFontOfSize:11], NSForegroundColorAttributeName: [NSColor colorWithCalibratedWhite:0.40 alpha:1]}];
    if (!self.revisionLayout.visibleCommits.count) {
        NSMutableParagraphStyle *style = [NSMutableParagraphStyle new]; style.alignment = NSTextAlignmentCenter;
        [@"暂无可显示的历史" drawInRect:NSMakeRect(12, 84, MAX(0, self.bounds.size.width - 24), 60)
            withAttributes:@{NSFontAttributeName: [NSFont systemFontOfSize:13], NSForegroundColorAttributeName: NSColor.secondaryLabelColor, NSParagraphStyleAttributeName: style}];
        return;
    }
    for (NSUInteger pass = 0; pass < 2; pass++) {
        for (TGCommit *commit in self.revisionLayout.visibleCommits) {
            for (NSString *parent in self.revisionLayout.displayParents[commit.oid]) {
                BOOL selected = commit.row == self.selectedRow || commit.row == self.secondarySelectedRow || self.model.commitByOID[parent].row == self.selectedRow || self.model.commitByOID[parent].row == self.secondarySelectedRow;
                if (selected != (pass == 1)) continue;
                NSArray<NSValue *> *points = self.revisionLayout.edgePaths[[NSString stringWithFormat:@"%@/%@", commit.oid, parent]];
                if (points.count < 2) continue;
                NSColor *color = selected ? [NSColor colorWithCalibratedRed:0.08 green:0.32 blue:0.70 alpha:1] : [NSColor colorWithCalibratedWhite:0.18 alpha:1];
                NSBezierPath *path = [NSBezierPath bezierPath];
                [path moveToPoint:points.firstObject.pointValue];
                for (NSUInteger i = 1; i < points.count; i++) [path lineToPoint:points[i].pointValue];
                path.lineWidth = MAX(2,1/(self.enclosingScrollView.magnification?:1));
                path.lineJoinStyle = NSLineJoinStyleRound;
                [color setStroke]; [path stroke];
                if (self.arrowsToDescendants) [self drawArrowHeadAt:points.firstObject.pointValue from:points[1].pointValue color:color];
                else [self drawArrowHeadAt:points.lastObject.pointValue from:points[points.count - 2].pointValue color:color];
            }
        }
    }
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.alignment = NSTextAlignmentLeft;
    paragraph.lineBreakMode = NSLineBreakByClipping;
    for (TGCommit *commit in self.revisionLayout.visibleCommits) {
        NSRect rect = rects[commit.oid].rectValue;
        if (!NSIntersectsRect(NSInsetRect(rect, -4, -4), dirtyRect)) continue;
        NSArray<TGRef *> *refs = TGNodeRefs(commit, self.model);
        NSArray<NSString *> *labels = TGNodeLabels(commit, self.model);
        NSBezierPath *outline = [NSBezierPath bezierPathWithRoundedRect:rect xRadius:5 yRadius:5];
        [NSGraphicsContext saveGraphicsState];
        [outline addClip];
        for (NSUInteger row = 0; row < labels.count; row++) {
            TGRef *ref = row < refs.count ? refs[row] : nil;
            NSColor *fill = ref ? [self colorForRef:ref] : [NSColor colorWithSRGBRed:1 green:0.9 blue:0.9 alpha:1];
            NSRect lineRect = NSMakeRect(rect.origin.x, rect.origin.y + row * TGRevisionLineHeight, rect.size.width, TGRevisionLineHeight);
            [fill setFill]; NSRectFill(lineRect);
            NSDictionary *attributes = @{NSFontAttributeName: TGRevisionFont(),
                                         NSForegroundColorAttributeName: TGGraphTextColor(fill), NSParagraphStyleAttributeName: paragraph};
            [labels[row] drawInRect:NSMakeRect(lineRect.origin.x + 20, lineRect.origin.y + 5, lineRect.size.width - 40, 16) withAttributes:attributes];
        }
        [NSGraphicsContext restoreGraphicsState];
        if (commit.row == self.selectedRow || commit.row == self.secondarySelectedRow) {
            [[NSColor colorWithCalibratedRed:0.08 green:0.32 blue:0.70 alpha:1] setStroke];
            NSBezierPath *selection = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(rect, -1.5, -1.5) xRadius:6 yRadius:6];
            selection.lineWidth = 2.0;
            if (commit.row == self.secondarySelectedRow) { CGFloat dash[]={4,2}; [selection setLineDash:dash count:2 phase:0]; }
            [selection stroke];
        }
    }
}

- (void)drawRect:(NSRect)dirtyRect {
    [super drawRect:dirtyRect];
    [[NSColor colorWithCalibratedWhite:0.985 alpha:1.0] setFill];
    NSRectFill(self.bounds);
    if (!self.model) return;
    if (self.graphOnly) {
        [NSGraphicsContext saveGraphicsState];
        NSAffineTransform *translation = [NSAffineTransform transform];
        [translation translateXBy:self.graphOffset.x yBy:self.graphOffset.y]; [translation concat];
        [self drawRevisionGraph:NSOffsetRect(dirtyRect, -self.graphOffset.x, -self.graphOffset.y)];
        [NSGraphicsContext restoreGraphicsState];
        return;
    }

    CGFloat rowHeight = self.rowHeight;
    CGFloat refX = self.refColumnX;

    // Paint every row background BEFORE edges. Painting backgrounds afterward
    // erased the connections on alternating rows and on the selected row.
    for (TGCommit *commit in self.model.commits) {
        CGFloat y = TGGraphTop + commit.row * rowHeight;
        NSRect rowRect = NSMakeRect(0, y, self.bounds.size.width, rowHeight);
        if (!NSIntersectsRect(rowRect, dirtyRect)) continue;
        if (commit.row == self.selectedRow) {
            [[NSColor colorWithCalibratedRed:0.88 green:0.94 blue:1.0 alpha:1.0] setFill];
            NSRectFill(rowRect);
        } else if (!self.graphOnly && commit.row % 2 == 1) {
            [[NSColor colorWithCalibratedWhite:0.97 alpha:1.0] setFill];
            NSRectFill(rowRect);
        }
        if (!self.graphOnly) {
            [[NSColor colorWithCalibratedWhite:0.91 alpha:1.0] setFill];
            NSRectFill(NSMakeRect(0, y + rowHeight - 0.5, self.bounds.size.width, 0.5));
        }
    }

    // Intersect the center-to-center line with each box border. One straight,
    // solid segment joins the boxes, even for diagonal fork/merge edges.
    for (TGCommit *commit in self.model.commits) {
        NSRect sourceBox = [self boxForCommit:commit];
        for (NSString *parentOID in commit.parents) {
            TGCommit *parent = self.model.commitByOID[parentOID];
            if (!parent) continue;
            NSRect parentBox = [self boxForCommit:parent];
            [self drawConnectionFromRect:sourceBox toRect:parentBox color:[self colorForLane:commit.lane]];
        }
    }

    NSDictionary *subjectAttrs = @{
        NSFontAttributeName: [NSFont systemFontOfSize:13 weight:NSFontWeightRegular],
        NSForegroundColorAttributeName: [NSColor colorWithCalibratedWhite:0.16 alpha:1.0],
    };
    NSDictionary *metaAttrs = @{
        NSFontAttributeName: [NSFont monospacedSystemFontOfSize:11 weight:NSFontWeightRegular],
        NSForegroundColorAttributeName: [NSColor secondaryLabelColor],
    };

    for (TGCommit *commit in self.model.commits) {
        CGFloat y = TGGraphTop + commit.row * rowHeight;
        NSRect rowRect = NSMakeRect(0, y, self.bounds.size.width, rowHeight);
        if (!NSIntersectsRect(rowRect, dirtyRect)) continue;
        [self drawCommitBox:commit];
        CGFloat nodeY = NSMidY([self boxForCommit:commit]);

        // Keep refs beyond all graph lanes, so long names cannot cover arrows
        // or the ID box of a commit in a different lane.
        CGFloat labelX = refX;
        for (TGRef *ref in commit.refs) {
            BOOL isCurrent = [ref.name isEqualToString:self.model.currentRefName];
            [self drawPillWithText:ref.name atX:labelX y:nodeY color:[self colorForRef:ref] current:isCurrent];
            labelX += [self widthForRef:ref] + 7.0;
        }
        if (!self.graphOnly) {
            CGFloat subjectX = MAX(labelX + 4.0, 315.0);
            CGFloat subjectWidth = MAX(160.0, self.bounds.size.width - subjectX - 180.0);
            [commit.subject drawInRect:NSMakeRect(subjectX, y + 8.0, subjectWidth, 18.0) withAttributes:subjectAttrs];
            [commit.shortOID drawAtPoint:NSMakePoint(self.bounds.size.width - 162.0, y + 8.0) withAttributes:metaAttrs];
            [commit.date drawAtPoint:NSMakePoint(self.bounds.size.width - 162.0, y + 25.0) withAttributes:metaAttrs];
        }
    }
}

- (void)selectAtWindowPoint:(NSPoint)location {
    NSPoint point = [self convertPoint:location fromView:nil];
    NSInteger row = NSNotFound;
    if (self.graphOnly) {
        for (TGCommit *commit in self.revisionLayout.visibleCommits) {
            if (NSPointInRect(point, [self revisionRectForOID:commit.oid])) { row = commit.row; break; }
        }
    } else row = (NSInteger)floor((point.y - TGGraphTop) / self.rowHeight);
    if (row < 0 || row >= (NSInteger)self.model.commits.count) {
        if (!self.extendingSelection) self.selectedRow=self.secondarySelectedRow=NSNotFound;
        [self setNeedsDisplay:YES]; return;
    }
    if (self.graphOnly && self.extendingSelection) {
        if (row==self.selectedRow) { self.selectedRow=self.secondarySelectedRow; self.secondarySelectedRow=NSNotFound; }
        else if (row==self.secondarySelectedRow) self.secondarySelectedRow=NSNotFound;
        else if (self.selectedRow!=NSNotFound) self.secondarySelectedRow=row;
        else self.selectedRow=row;
    } else { self.selectedRow=(self.graphOnly && self.selectedRow==row) ? NSNotFound : row; self.secondarySelectedRow=NSNotFound; }
    [self setNeedsDisplay:YES];
    if ([self.delegate respondsToSelector:@selector(graphCanvasDidSelectCommit:)])
        [self.delegate graphCanvasDidSelectCommit:self.model.commits[(NSUInteger)row]];
}

- (NSMenu *)menuForEvent:(NSEvent *)event {
    if (!self.graphOnly || ![self.delegate respondsToSelector:@selector(graphCanvasMenu)]) return nil;
    NSPoint point=[self convertPoint:event.locationInWindow fromView:nil];
    for (TGCommit *c in self.revisionLayout.visibleCommits) if (NSPointInRect(point,[self revisionRectForOID:c.oid])) {
        if (self.secondarySelectedRow==NSNotFound && c.row!=self.selectedRow) {self.selectedRow=c.row;[self setNeedsDisplay:YES];[self.delegate graphCanvasDidSelectCommit:c];}
        break;
    }
    return [self.delegate graphCanvasMenu];
}

- (void)resetCursorRects {
    if (self.graphOnly) [self addCursorRect:self.visibleRect cursor:NSCursor.openHandCursor];
}

- (void)mouseDown:(NSEvent *)event {
    if (!self.model) return;
    if (!self.graphOnly) { [self selectAtWindowPoint:event.locationInWindow]; return; }
    self.extendingSelection=(event.modifierFlags & NSEventModifierFlagCommand)!=0;
    self.trackingPan = YES; self.draggingCanvas = NO;
    self.panStartInWindow = event.locationInWindow;
    self.panStartOrigin = self.enclosingScrollView.contentView.bounds.origin;
}

- (void)mouseDragged:(NSEvent *)event {
    if (!self.trackingPan) return;
    CGFloat dx = event.locationInWindow.x - self.panStartInWindow.x;
    CGFloat dy = event.locationInWindow.y - self.panStartInWindow.y;
    if (!self.draggingCanvas && hypot(dx, dy) < 4) return;
    if (!self.draggingCanvas && [self.delegate respondsToSelector:@selector(graphCanvasDidBeginPanning)])
        [self.delegate graphCanvasDidBeginPanning];
    self.draggingCanvas = YES;
    [NSCursor.closedHandCursor set];
    NSScrollView *scroll = self.enclosingScrollView;
    CGFloat zoom = MAX(0.01, scroll.magnification);
    // Window coordinates point up; the graph document points down. Use the
    // original window point so scrolling cannot feed back into the drag delta.
    [scroll.contentView scrollToPoint:NSMakePoint(self.panStartOrigin.x - dx / zoom, self.panStartOrigin.y + dy / zoom)];
    [scroll reflectScrolledClipView:scroll.contentView];
}

- (void)mouseUp:(NSEvent *)event {
    (void)event;
    if (!self.trackingPan) return;
    if (!self.draggingCanvas) [self selectAtWindowPoint:self.panStartInWindow];
    self.trackingPan = NO; self.draggingCanvas = NO;
    [NSCursor.openHandCursor set];
    [self.window invalidateCursorRectsForView:self];
}

@end

// Handle Command-scroll only inside the graph; ordinary wheel scrolling
// continues through NSScrollView. No global event monitor or input permission.
@interface TGGraphScrollView : NSScrollView
@property(nonatomic, copy) void (^commandZoom)(CGFloat factor, NSPoint anchor);
@end

@implementation TGGraphScrollView
- (void)scrollWheel:(NSEvent *)event {
    if (!(event.modifierFlags & NSEventModifierFlagCommand) || !self.commandZoom) {
        [super scrollWheel:event];
        return;
    }
    CGFloat delta = event.scrollingDeltaY;
    if (!isfinite(delta) || delta == 0) return;
    NSPoint anchor = [self.documentView convertPoint:event.locationInWindow fromView:nil];
    CGFloat exponent = MAX(-1.0, MIN(1.0, delta * (event.hasPreciseScrollingDeltas ? 0.01 : 0.12)));
    self.commandZoom(event.hasPreciseScrollingDeltas ? exp(exponent) : (delta>0?1/0.9:0.9), anchor);

}
- (void)magnifyWithEvent:(NSEvent *)event {
    if (self.commandZoom) {
        self.commandZoom(MAX(0.01, 1 + event.magnification), [self.documentView convertPoint:event.locationInWindow fromView:nil]);
    } else [super magnifyWithEvent:event];
}
- (void)smartMagnifyWithEvent:(NSEvent *)event {
    if (self.commandZoom) {
        self.commandZoom(1 / self.magnification, [self.documentView convertPoint:event.locationInWindow fromView:nil]);
    } else [super smartMagnifyWithEvent:event];
}
@end

@interface TGBranchCellView : NSTableCellView
@property(nonatomic, strong) NSTextField *timeLabel;
@property(nonatomic, strong) NSView *dot;
@end
@implementation TGBranchCellView
@end

@interface TGAppDelegate : NSObject <NSApplicationDelegate, NSWindowDelegate, NSSplitViewDelegate, NSTableViewDataSource, NSTableViewDelegate, TGGraphCanvasDelegate>
@property(nonatomic, strong) NSWindow *window;
@property(nonatomic, strong) NSTableView *branchTable;
@property(nonatomic, strong) TGGraphScrollView *graphScrollView;
@property(nonatomic, strong) TGGraphCanvasView *graphView;
@property(nonatomic, strong) NSPopUpButton *leftBranchPopup;
@property(nonatomic, strong) NSPopUpButton *rightBranchPopup;
@property(nonatomic, strong) NSTextField *comparisonSummary;
@property(nonatomic, strong) NSTextField *comparisonDetail;
@property(nonatomic, strong) NSTextField *repositoryLabel;
@property(nonatomic, strong) NSTextField *commitDetail;
@property(nonatomic, strong) NSTextField *statusLabel;
@property(nonatomic, strong) NSButton *graphModeButton;
@property(nonatomic, strong) NSView *topBar;
@property(nonatomic, strong) NSSplitView *splitView;
@property(nonatomic, strong) NSView *mainPane;
@property(nonatomic, strong) NSView *graphWorkspace;
@property(nonatomic, strong) NSButton *fullscreenButton;
@property(nonatomic, strong) NSTextField *zoomLabel;
@property(nonatomic, strong) NSTextField *graphCountLabel;
@property(nonatomic, assign) BOOL graphFullscreen;
@property(nonatomic, assign) BOOL fullscreenTransition;
@property(nonatomic, assign) BOOL updatingGraphViewport;
@property(nonatomic, assign) CGFloat layoutViewportWidth;
@property(nonatomic, assign) BOOL fitsGraphWidth;
@property(nonatomic, copy) NSString *repoPath;
@property(nonatomic, strong) TGRepositoryService *service;
@property(nonatomic, strong) TGGraphOptions *graphOptions;
@property(nonatomic) NSUInteger loadGeneration;
@property(nonatomic, strong) NSView *graphOverview;
@property(nonatomic, strong) NSMutableArray<NSWindow *> *graphDetailWindows;
@property(nonatomic, strong) NSMutableArray<NSWindowController *> *graphBrowsers;
@property(nonatomic, copy) NSString *graphSearch;
@property(nonatomic) BOOL graphSearchRegex;
@property(nonatomic) BOOL graphSearchCase;
@property(nonatomic) BOOL graphSearchRef;
@property(nonatomic, copy) NSString *graphSearchLastOID;
@property(nonatomic, strong) TGGraphModel *model;
@end

@interface TGAppDelegate (GraphTools)
- (void)installGraphTools:(NSView *)toolbar;
- (NSMenu *)graphToolsMenu;
@end

@implementation TGAppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    (void)notification;
    [self buildWindow];
    [self.window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
    // Show the main page first. The repository picker is opened only after
    // the user clicks “Open Repository”, so startup never appears blocked by
    // a modal panel that may be behind another application window.
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)application {
    (void)application;
    return YES;
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)application hasVisibleWindows:(BOOL)visible {
    (void)visible;
    // A comparison window can keep the app alive after the main window closes.
    // Reuse the main window so the repository, selection and zoom are preserved.
    if (!self.window) [self buildWindow];
    if (self.window.isMiniaturized) [self.window deminiaturize:nil];
    [self.window makeKeyAndOrderFront:nil];
    [application activateIgnoringOtherApps:YES];
    return NO; // The reopen event has been handled here.
}

- (BOOL)application:(NSApplication *)application openFile:(NSString *)filename {
    (void)application;
    [self loadRepositoryAtPath:filename];
    return YES;
}

- (void)buildWindow {
    if (!self.graphOptions) {
        self.graphOptions=[TGGraphOptions new];
        NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
        if ([defaults objectForKey:@"GraphShowTags"]) self.graphOptions.showTags=[defaults boolForKey:@"GraphShowTags"];
        self.graphOptions.showBranchings=[defaults boolForKey:@"GraphShowBranchings"];
    }
    self.fitsGraphWidth = YES;
    NSRect frame = NSMakeRect(0, 0, 1320, 820);
    self.window = [[NSWindow alloc] initWithContentRect:frame
                                               styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable | NSWindowStyleMaskMiniaturizable)
                                                 backing:NSBackingStoreBuffered
                                                   defer:NO];
    NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    self.window.title = version.length ? [@"TeaGit " stringByAppendingString:version] : @"TeaGit";
    self.window.releasedWhenClosed = NO;
    self.window.delegate = self;
    self.window.collectionBehavior |= NSWindowCollectionBehaviorFullScreenPrimary;
    self.window.minSize = NSMakeSize(920, 560);
    [self.window center];

    NSView *content = self.window.contentView;
    CGFloat topHeight = 56.0;
    NSView *topBar = [[NSView alloc] initWithFrame:NSMakeRect(0, content.bounds.size.height - topHeight, content.bounds.size.width, topHeight)];
    self.topBar = topBar;
    topBar.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    [content addSubview:topBar];

    NSTextField *title = [NSTextField labelWithString:@"TeaGit"];
    title.font = [NSFont systemFontOfSize:22 weight:NSFontWeightSemibold];
    title.frame = NSMakeRect(20, 17, 82, 28);
    [topBar addSubview:title];

    NSButton *compareButton = [NSButton buttonWithTitle:@"比较两个文件…" target:self action:@selector(compareTwoFiles:)];
    compareButton.bezelStyle = NSBezelStyleRounded;
    compareButton.frame = NSMakeRect(106, 15, 122, 28);
    compareButton.toolTip = @"选择修改前、修改后的两个本地文件（⌘⇧O）";
    [topBar addSubview:compareButton];

    self.repositoryLabel = [NSTextField labelWithString:@"比较本地文件无需打开 Git 仓库"];
    self.repositoryLabel.textColor = [NSColor secondaryLabelColor];
    self.repositoryLabel.font = [NSFont systemFontOfSize:12];
    self.repositoryLabel.frame = NSMakeRect(238, 19, content.bounds.size.width - 666, 24);
    self.repositoryLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    self.repositoryLabel.autoresizingMask = NSViewWidthSizable;
    [topBar addSubview:self.repositoryLabel];

    self.graphModeButton = [NSButton checkboxWithTitle:@"分支关系图" target:self action:@selector(toggleGraphMode:)];
    self.graphModeButton.state = NSControlStateValueOn;
    self.graphModeButton.toolTip = @"显示分支与 Git 保留的关键历史节点；取消勾选可查看提交列表";
    self.graphModeButton.frame = NSMakeRect(content.bounds.size.width - 414, 17, 92, 24);
    self.graphModeButton.autoresizingMask = NSViewMinXMargin;
    [topBar addSubview:self.graphModeButton];

    NSButton *openButton = [NSButton buttonWithTitle:@"Open Repository…" target:self action:@selector(showOpenPanel:)];
    openButton.bezelStyle = NSBezelStyleRounded;
    openButton.frame = NSMakeRect(content.bounds.size.width - 314, 15, 132, 28);
    openButton.autoresizingMask = NSViewMinXMargin;
    [topBar addSubview:openButton];

    NSButton *fetchButton = [NSButton buttonWithTitle:@"Fetch" target:self action:@selector(fetchRepository:)];
    fetchButton.bezelStyle = NSBezelStyleRounded;
    fetchButton.frame = NSMakeRect(content.bounds.size.width - 174, 15, 68, 28);
    fetchButton.autoresizingMask = NSViewMinXMargin;
    [topBar addSubview:fetchButton];

    NSButton *refreshButton = [NSButton buttonWithTitle:@"Refresh" target:self action:@selector(refreshRepository:)];
    refreshButton.bezelStyle = NSBezelStyleRounded;
    refreshButton.frame = NSMakeRect(content.bounds.size.width - 94, 15, 74, 28);
    refreshButton.autoresizingMask = NSViewMinXMargin;
    [topBar addSubview:refreshButton];

    NSSplitView *split = [[NSSplitView alloc] initWithFrame:NSMakeRect(0, 0, content.bounds.size.width, content.bounds.size.height - topHeight)];
    self.splitView = split;
    split.delegate = self;
    split.vertical = YES;
    split.dividerStyle = NSSplitViewDividerStyleThin;
    split.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [content addSubview:split];

    NSView *sidebar = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 240, split.bounds.size.height)];
    NSView *main = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 900, split.bounds.size.height)];
    self.mainPane = main;
    [split addSubview:sidebar];
    [split addSubview:main];
    [split setPosition:246 ofDividerAtIndex:0];
    [self splitView:split resizeSubviewsWithOldSize:split.bounds.size];

    NSTextField *branchTitle = [NSTextField labelWithString:@"引用 · 最新在上"];
    branchTitle.toolTip = @"按分支指向的提交时间排序（本机时区）。最新仅表示时间，包含关系请看分支比较。";
    branchTitle.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
    branchTitle.frame = NSMakeRect(18, sidebar.bounds.size.height - 40, 200, 22);
    branchTitle.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    [sidebar addSubview:branchTitle];

    self.statusLabel = [NSTextField labelWithString:@"Fetch before comparing remote refs"];
    self.statusLabel.font = [NSFont systemFontOfSize:11];
    self.statusLabel.textColor = [NSColor tertiaryLabelColor];
    self.statusLabel.frame = NSMakeRect(18, 10, 210, 18);
    self.statusLabel.autoresizingMask = NSViewWidthSizable | NSViewMaxYMargin;
    [sidebar addSubview:self.statusLabel];

    self.branchTable = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 240, sidebar.bounds.size.height - 54)];
    NSTableColumn *branchColumn = [[NSTableColumn alloc] initWithIdentifier:@"branch"];
    branchColumn.width = 232;
    [self.branchTable addTableColumn:branchColumn];
    self.branchTable.headerView = nil;
    self.branchTable.rowHeight = 46;
    self.branchTable.usesAlternatingRowBackgroundColors = YES;
    self.branchTable.delegate = self;
    self.branchTable.dataSource = self;
    NSScrollView *branchScroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(8, 32, sidebar.bounds.size.width - 16, sidebar.bounds.size.height - 78)];
    branchScroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    branchScroll.hasVerticalScroller = YES;
    branchScroll.borderType = NSBezelBorder;
    branchScroll.documentView = self.branchTable;
    [sidebar addSubview:branchScroll];

    CGFloat mainHeight = main.bounds.size.height;
    NSView *compareBar = [[NSView alloc] initWithFrame:NSMakeRect(0, mainHeight - 86, main.bounds.size.width, 86)];
    compareBar.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    [main addSubview:compareBar];

    NSTextField *compareTitle = [NSTextField labelWithString:@"Branch relationship"];
    compareTitle.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
    compareTitle.frame = NSMakeRect(20, 55, 180, 20);
    [compareBar addSubview:compareTitle];

    self.leftBranchPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(20, 18, 220, 28) pullsDown:NO];
    self.leftBranchPopup.target = self;
    self.leftBranchPopup.action = @selector(branchPopupChanged:);
    [compareBar addSubview:self.leftBranchPopup];

    NSTextField *arrow = [NSTextField labelWithString:@"→"];
    arrow.font = [NSFont systemFontOfSize:18 weight:NSFontWeightMedium];
    arrow.alignment = NSTextAlignmentCenter;
    arrow.frame = NSMakeRect(246, 20, 30, 24);
    [compareBar addSubview:arrow];

    self.rightBranchPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(282, 18, 220, 28) pullsDown:NO];
    self.rightBranchPopup.target = self;
    self.rightBranchPopup.action = @selector(branchPopupChanged:);
    [compareBar addSubview:self.rightBranchPopup];

    self.comparisonSummary = [NSTextField labelWithString:@"Open a repository"];
    self.comparisonSummary.font = [NSFont systemFontOfSize:14 weight:NSFontWeightSemibold];
    self.comparisonSummary.frame = NSMakeRect(530, 42, 330, 22);
    self.comparisonSummary.autoresizingMask = NSViewWidthSizable;
    [compareBar addSubview:self.comparisonSummary];

    self.comparisonDetail = [NSTextField labelWithString:@"Choose two branches to see which commits each branch contains."];
    self.comparisonDetail.font = [NSFont systemFontOfSize:11];
    self.comparisonDetail.textColor = [NSColor secondaryLabelColor];
    self.comparisonDetail.frame = NSMakeRect(530, 20, 420, 18);
    self.comparisonDetail.autoresizingMask = NSViewWidthSizable;
    [compareBar addSubview:self.comparisonDetail];

    self.commitDetail = [NSTextField labelWithString:@"点击分支或关键节点查看详情；按住左键拖动关系图。"];
    self.commitDetail.font = [NSFont systemFontOfSize:12];
    self.commitDetail.textColor = [NSColor secondaryLabelColor];
    self.commitDetail.lineBreakMode = NSLineBreakByTruncatingTail;
    self.commitDetail.frame = NSMakeRect(18, 12, main.bounds.size.width - 36, 74);
    self.commitDetail.autoresizingMask = NSViewWidthSizable | NSViewMaxYMargin;

    NSView *detailBar = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, main.bounds.size.width, 100)];
    detailBar.autoresizingMask = NSViewWidthSizable | NSViewMaxYMargin;
    [detailBar addSubview:self.commitDetail];
    [main addSubview:detailBar];

    self.graphView = [[TGGraphCanvasView alloc] initWithFrame:NSMakeRect(0, 0, main.bounds.size.width, 400)];
    self.graphView.delegate = self;
    self.graphWorkspace = [[NSView alloc] initWithFrame:NSMakeRect(0, 100, main.bounds.size.width, mainHeight - 186)];
    self.graphWorkspace.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [main addSubview:self.graphWorkspace];
    CGFloat toolbarHeight = 44;
    NSView *graphToolbar = [[NSView alloc] initWithFrame:NSMakeRect(0, self.graphWorkspace.bounds.size.height - toolbarHeight, main.bounds.size.width, toolbarHeight)];
    graphToolbar.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    [self.graphWorkspace addSubview:graphToolbar];
    self.fullscreenButton = [NSButton buttonWithTitle:@"全屏关系图" target:self action:@selector(toggleGraphFullscreen:)];
    self.fullscreenButton.frame = NSMakeRect(12, 8, 114, 28);
    self.fullscreenButton.toolTip = @"让关系图占满屏幕，按 Esc 或退出全屏返回";
    [graphToolbar addSubview:self.fullscreenButton];
    NSButton *zoomOut = [NSButton buttonWithTitle:@"−" target:self action:@selector(zoomGraph:)];
    zoomOut.tag = -1;
    zoomOut.frame = NSMakeRect(134, 8, 30, 28);
    zoomOut.toolTip = @"缩小，查看更多分支";
    [graphToolbar addSubview:zoomOut];
    self.zoomLabel = [NSTextField labelWithString:@"100%"];
    self.zoomLabel.frame = NSMakeRect(164, 13, 48, 18);
    self.zoomLabel.alignment = NSTextAlignmentCenter;
    self.zoomLabel.font = [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightRegular];
    [graphToolbar addSubview:self.zoomLabel];
    NSButton *zoomIn = [NSButton buttonWithTitle:@"＋" target:self action:@selector(zoomGraph:)];
    zoomIn.tag = 1;
    zoomIn.frame = NSMakeRect(212, 8, 30, 28);
    zoomIn.toolTip = @"放大分支名称；也可用 ⌘ Command + 滚轮";
    [graphToolbar addSubview:zoomIn];
    NSButton *fit = [NSButton buttonWithTitle:@"适应宽度" target:self action:@selector(fitGraphWidth:)];
    fit.frame = NSMakeRect(250, 8, 86, 28);
    [graphToolbar addSubview:fit];
    self.graphCountLabel = [NSTextField labelWithString:@""];
    self.graphCountLabel.frame = NSMakeRect(350, 13, MAX(0, main.bounds.size.width - 362), 18);
    self.graphCountLabel.autoresizingMask = NSViewWidthSizable;
    self.graphCountLabel.font = [NSFont systemFontOfSize:11];
    self.graphCountLabel.textColor = NSColor.secondaryLabelColor;
    [graphToolbar addSubview:self.graphCountLabel];
    self.graphScrollView = [[TGGraphScrollView alloc] initWithFrame:NSMakeRect(0, 0, main.bounds.size.width, self.graphWorkspace.bounds.size.height - toolbarHeight)];
    __weak TGAppDelegate *weakSelf = self;
    self.graphScrollView.commandZoom = ^(CGFloat factor, NSPoint anchor) {
        [weakSelf zoomGraphByFactor:factor anchor:anchor];
    };
    self.graphScrollView.toolTip = @"按住鼠标左键拖动关系图；⌘ Command + 滚轮缩放；适应宽度恢复居中";
    self.graphScrollView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.graphScrollView.hasVerticalScroller = YES;
    self.graphScrollView.hasHorizontalScroller = NO;
    self.graphScrollView.scrollerStyle = NSScrollerStyleOverlay;
    self.graphScrollView.autohidesScrollers = YES;
    self.graphScrollView.allowsMagnification = YES;
    self.graphScrollView.minMagnification = 0.01;
    self.graphScrollView.maxMagnification = 2.0;
    self.graphScrollView.borderType = NSNoBorder;
    self.graphScrollView.backgroundColor = [NSColor colorWithCalibratedWhite:0.985 alpha:1.0];
    self.graphScrollView.documentView = self.graphView;
    [self.graphWorkspace addSubview:self.graphScrollView];
    self.graphScrollView.contentView.postsFrameChangedNotifications = YES;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(graphViewportChanged:) name:NSViewFrameDidChangeNotification object:self.graphScrollView.contentView];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(graphMagnificationChanged:) name:NSScrollViewDidEndLiveMagnifyNotification object:self.graphScrollView];
    [self installGraphTools:graphToolbar];
}

- (void)splitView:(NSSplitView *)splitView resizeSubviewsWithOldSize:(NSSize)oldSize {
    (void)oldSize;
    if (splitView.subviews.count < 2) return;
    CGFloat sidebarWidth = MIN(246, splitView.bounds.size.width * 0.3);
    splitView.subviews[0].frame = NSMakeRect(0, 0, sidebarWidth, splitView.bounds.size.height);
    splitView.subviews[1].frame = NSMakeRect(sidebarWidth + splitView.dividerThickness, 0,
                                           MAX(0, splitView.bounds.size.width - sidebarWidth - splitView.dividerThickness), splitView.bounds.size.height);
}

- (void)updateGraphControls {
    self.zoomLabel.stringValue = [NSString stringWithFormat:@"%.0f%%", self.graphScrollView.magnification * 100];
    NSUInteger shown = self.graphView.graphOnly ? self.graphView.revisionLayout.visibleCommits.count : self.model.commits.count;
    NSUInteger branches = 0;
    for (TGCommit *commit in self.graphView.revisionLayout.visibleCommits) branches += commit.refs.count;
    self.graphCountLabel.stringValue = self.graphView.graphOnly
        ? [NSString stringWithFormat:@"%lu 个引用 · %lu 个节点", (unsigned long)branches, (unsigned long)shown]
        : [NSString stringWithFormat:@"%lu 条提交", (unsigned long)shown];
}

- (void)layoutGraphCanvas {
    CGFloat zoom = self.graphScrollView.magnification;
    NSSize viewport = self.graphScrollView.contentSize;
    [self.graphView layoutCanvasForViewport:NSMakeSize(viewport.width / zoom, viewport.height / zoom)];
}

- (void)centerGraphAtTop {
    if (self.graphView.graphOnly) {
        NSRect visible = self.graphScrollView.contentView.bounds;
        [self.graphView scrollPoint:NSMakePoint((self.graphView.frame.size.width - visible.size.width) / 2, self.graphView.graphOffset.y)];
    } else [self.graphView scrollPoint:NSZeroPoint];
}

- (void)rebuildGraphViewport {
    if (!self.model || self.updatingGraphViewport) return;
    self.updatingGraphViewport = YES;
    NSRect visible = self.graphScrollView.contentView.bounds;
    NSPoint previousOffset = self.graphView.graphOffset;
    self.layoutViewportWidth = self.graphScrollView.contentSize.width;
    // Natural coordinates remain stable across resizing and magnification.
    // Fit scales the whole graph; it never folds a layer into multiple rows.
    [self.graphView setModel:self.model contentWidth:self.graphView.graphOnly ? 0 : self.layoutViewportWidth];
    self.graphScrollView.hasHorizontalScroller = !self.graphView.graphOnly;
    self.graphScrollView.horizontalScrollElasticity = NSScrollElasticityNone;
    if (self.fitsGraphWidth) [self applyGraphFitScale];
    else {
        [self layoutGraphCanvas];
        NSSize now = self.graphScrollView.contentView.bounds.size;
        [self.graphView scrollPoint:NSMakePoint(NSMidX(visible) - previousOffset.x + self.graphView.graphOffset.x - now.width / 2,
            NSMinY(visible) - previousOffset.y + self.graphView.graphOffset.y)];
    }
    [self updateGraphControls];
    self.updatingGraphViewport = NO;
}

- (void)graphViewportChanged:(NSNotification *)notification {
    (void)notification;
    [self rebuildGraphViewport];
}

- (void)graphMagnificationChanged:(NSNotification *)notification {
    (void)notification;
    if (self.updatingGraphViewport) return;
    self.fitsGraphWidth = NO;
    [self rebuildGraphViewport];
}

- (void)graphCanvasDidBeginPanning {
    self.fitsGraphWidth = NO;
}

- (void)zoomGraphByFactor:(CGFloat)factor anchor:(NSPoint)anchor {
    if (!isfinite(factor) || factor <= 0) return;
    self.fitsGraphWidth = NO;
    CGFloat zoom = MAX(self.graphScrollView.minMagnification, MIN(self.graphScrollView.maxMagnification, self.graphScrollView.magnification * factor));
    NSPoint oldOffset = self.graphView.graphOffset;
    NSPoint windowPoint = [self.graphView convertPoint:anchor toView:nil];
    self.updatingGraphViewport = YES;
    [self.graphScrollView setMagnification:zoom centeredAtPoint:anchor];
    [self layoutGraphCanvas];
    NSPoint after = [self.graphView convertPoint:windowPoint fromView:nil];
    NSPoint origin = self.graphScrollView.contentView.bounds.origin;
    [self.graphView scrollPoint:NSMakePoint(origin.x + anchor.x - oldOffset.x + self.graphView.graphOffset.x - after.x,
        origin.y + anchor.y - oldOffset.y + self.graphView.graphOffset.y - after.y)];
    self.updatingGraphViewport = NO;
    [self updateGraphControls];
}

- (void)zoomGraph:(NSButton *)sender {
    NSRect visible = self.graphView.visibleRect;
    [self zoomGraphByFactor:sender.tag > 0 ? 1.0/0.9 : 0.9 anchor:NSMakePoint(NSMidX(visible), NSMidY(visible))];
}

- (void)fitGraphWidth:(id)sender {
    (void)sender;
    self.fitsGraphWidth = YES;
    [self applyGraphFitScale];
    [self updateGraphControls];
}

- (void)applyGraphFitScale {
    BOOL updating = self.updatingGraphViewport;
    self.updatingGraphViewport = YES;
    CGFloat naturalWidth = self.graphView.graphOnly ? self.graphView.revisionLayout.size.width : self.graphView.frame.size.width;
    CGFloat scale = MIN(1.0, (self.graphScrollView.contentSize.width - 1) / MAX(1.0, naturalWidth));
    [self.graphScrollView setMagnification:MAX(0.01, scale)];
    [self layoutGraphCanvas];
    [self centerGraphAtTop];
    self.updatingGraphViewport = updating;
}

// Move the same workspace into the window's content area during native macOS
// full screen. Model, zoom and selection survive; the sidebar stays intact.
- (void)setGraphFullscreenPresentation:(BOOL)fullscreen {
    self.graphFullscreen = fullscreen;
    self.topBar.hidden = fullscreen;
    self.splitView.hidden = fullscreen;
    [self.graphWorkspace removeFromSuperview];
    NSView *parent = fullscreen ? self.window.contentView : self.mainPane;
    self.graphWorkspace.frame = fullscreen ? parent.bounds : NSMakeRect(0, 100, parent.bounds.size.width, MAX(44, parent.bounds.size.height - 186));
    [parent addSubview:self.graphWorkspace];
    self.fullscreenButton.title = fullscreen ? @"退出全屏" : @"全屏关系图";
    self.fullscreenButton.keyEquivalent = fullscreen ? @"\033" : @"";
    self.fullscreenButton.keyEquivalentModifierMask = 0;
    [self rebuildGraphViewport];
}

- (void)toggleGraphFullscreen:(id)sender {
    if (!self.fullscreenTransition) [self.window toggleFullScreen:sender];
}

- (void)windowWillEnterFullScreen:(NSNotification *)notification {
    (void)notification;
    self.fullscreenTransition = YES;
    self.fullscreenButton.enabled = NO;
    [self setGraphFullscreenPresentation:YES];
}

- (void)windowDidEnterFullScreen:(NSNotification *)notification {
    (void)notification;
    self.fullscreenTransition = NO;
    self.fullscreenButton.enabled = YES;
    [self rebuildGraphViewport];
}

- (void)windowWillExitFullScreen:(NSNotification *)notification {
    (void)notification;
    self.fullscreenTransition = YES;
    self.fullscreenButton.enabled = NO;
}

- (void)windowDidExitFullScreen:(NSNotification *)notification {
    (void)notification;
    self.fullscreenTransition = NO;
    self.fullscreenButton.enabled = YES;
    [self setGraphFullscreenPresentation:NO];
}

- (void)windowDidFailToEnterFullScreen:(NSWindow *)window {
    [self windowDidExitFullScreen:[NSNotification notificationWithName:NSWindowDidExitFullScreenNotification object:window]];
}

- (void)windowDidFailToExitFullScreen:(NSWindow *)window {
    [self windowDidEnterFullScreen:[NSNotification notificationWithName:NSWindowDidEnterFullScreenNotification object:window]];
}

- (void)showOpenPanel:(id)sender {
    (void)sender;
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.canChooseFiles = NO;
    panel.canChooseDirectories = YES;
    panel.allowsMultipleSelection = NO;
    panel.prompt = @"Open Repository";
    panel.message = @"请选择包含 .git 目录的项目文件夹";
    NSModalResponse result = [panel runModal];
    if (result == NSModalResponseOK && panel.URL.path.length > 0) {
        [self loadRepositoryAtPath:panel.URL.path];
    }
}

- (void)refreshRepository:(id)sender {
    (void)sender;
    if (self.repoPath.length > 0) [self loadRepositoryAtPath:self.repoPath];
    else [self showOpenPanel:nil];
}

- (void)toggleGraphMode:(id)sender {
    (void)sender;
    self.graphView.graphOnly = self.graphModeButton.state == NSControlStateValueOn;
    self.graphOverview.hidden=!self.graphView.graphOnly || ![NSUserDefaults.standardUserDefaults boolForKey:@"GraphOverview"];
    if (self.model) {
        [self rebuildGraphViewport];
        [self.graphScrollView reflectScrolledClipView:self.graphScrollView.contentView];
    }
}

- (void)fetchRepository:(id)sender {
    (void)sender;
    if (!self.service || self.repoPath.length == 0) {
        [self showOpenPanel:nil];
        return;
    }
    self.statusLabel.stringValue = @"Fetching remotes…";
    TGRepositoryService *service = self.service;
    NSString *path = self.repoPath;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        int code = 0;
        [service runGit:@[@"fetch", @"--all", @"--prune"] code:&code error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (code != 0) {
                self.statusLabel.stringValue = @"Fetch failed";
                NSAlert *alert = [[NSAlert alloc] init];
                alert.messageText = @"TeaGit could not fetch the remotes";
                alert.informativeText = error.localizedDescription ?: @"Git returned an error while fetching.";
                [alert beginSheetModalForWindow:self.window completionHandler:nil];
            } else {
                self.statusLabel.stringValue = @"Fetch complete · refreshing history";
                [self loadRepositoryAtPath:path];
            }
        });
    });
}

- (void)loadRepositoryAtPath:(NSString *)path {
    path = [path stringByStandardizingPath];
    if ([path.lastPathComponent isEqualToString:@".git"]) {
        path = [path stringByDeletingLastPathComponent];
    }
    NSUInteger generation=++self.loadGeneration;
    TGGraphOptions *options=[self.graphOptions copy];
    if(self.repoPath.length && ![self.repoPath isEqual:path]) {options.scope=0;options.fromRefs=@"";options.toRefs=@"";}
    self.repositoryLabel.stringValue = [NSString stringWithFormat:@"Loading %@…", path.lastPathComponent ?: path];
    self.statusLabel.stringValue = @"Reading Git history…";
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        TGRepositoryService *service = [[TGRepositoryService alloc] initWithPath:path];
        service.graphOptions=options;
        NSError *error = nil;
        TGGraphModel *model = [service loadModelWithError:&error];
        // Compute native geometry on the worker; the UI consumes the cached result.
        if (model) (void)[[TGRevisionLayout alloc] initWithModel:model contentWidth:0];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation!=self.loadGeneration) return;
            if (!model) {
                self.statusLabel.stringValue = @"Unable to load repository";
                NSAlert *alert = [[NSAlert alloc] init];
                alert.messageText = @"TeaGit could not open this repository";
                alert.informativeText = error.localizedDescription ?: @"The selected folder does not contain a readable Git repository.";
                [alert beginSheetModalForWindow:self.window completionHandler:nil];
                return;
            }
            self.repoPath = model.repoRoot.length > 0 ? model.repoRoot : path;
            self.service = service;
            self.graphOptions=options;
            self.model = model;
            self.repositoryLabel.stringValue = [NSString stringWithFormat:@"%@  ·  %ld commits  ·  %ld refs", self.repoPath.lastPathComponent ?: self.repoPath, (long)model.commits.count, (long)model.refs.count];
            self.statusLabel.stringValue = @"本地引用时间 · Fetch 更新远程";
            [self applyModel:model];
        });
    });
}

- (void)applyModel:(TGGraphModel *)model {
    self.model = model;
    [self rebuildGraphViewport];
    [self.branchTable deselectAll:nil];
    [self.branchTable reloadData];
    self.commitDetail.stringValue = self.graphView.graphOnly ? @"点击分支或关键节点查看详情；按住左键拖动关系图。" : @"Click a commit to see its details.";
    [self.leftBranchPopup removeAllItems];
    [self.rightBranchPopup removeAllItems];
    for (TGRef *ref in model.refs) {
        NSString *title=ref.kind==TGRefKindTag?[@"标签 · " stringByAppendingString:ref.name]:ref.name;
        [self.leftBranchPopup addItemWithTitle:title];
        [self.rightBranchPopup addItemWithTitle:title];
    }
    if (model.refs.count > 0) {
        NSString *current = model.currentRefName;
        NSInteger leftIndex = current.length ? [self.leftBranchPopup indexOfItemWithTitle:current] : NSNotFound;
        if (leftIndex == NSNotFound || leftIndex < 0) leftIndex = 0;
        [self.leftBranchPopup selectItemAtIndex:leftIndex];
        NSInteger rightIndex = model.refs.count > 1 && leftIndex == 0 ? 1 : 0;
        [self.rightBranchPopup selectItemAtIndex:rightIndex];
        [self updateComparison];
    }
    [self centerGraphAtTop];
}

- (void)branchPopupChanged:(id)sender {
    (void)sender;
    [self updateComparison];
}

- (void)updateComparison {
    if (!self.service || self.leftBranchPopup.selectedItem.title.length == 0 || self.rightBranchPopup.selectedItem.title.length == 0) return;
    NSError *error = nil;
    TGRef *left=self.model.refs[self.leftBranchPopup.indexOfSelectedItem],*right=self.model.refs[self.rightBranchPopup.indexOfSelectedItem];
    TGComparison *comparison = [self.service compareRef:left.fullName?:left.name withRef:right.fullName?:right.name error:&error];
    if (!comparison) {
        self.comparisonSummary.stringValue = @"Comparison unavailable";
        self.comparisonDetail.stringValue = error.localizedDescription ?: @"Git could not compare these refs.";
        self.comparisonSummary.textColor = [NSColor systemRedColor];
        return;
    }
    self.comparisonSummary.stringValue = comparison.summary;
    self.comparisonDetail.stringValue = comparison.detail;
    self.comparisonSummary.textColor = comparison.color;
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView {
    (void)tableView;
    return self.model.refs.count;
}

- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)tableColumn row:(NSInteger)row {
    TGBranchCellView *cell = [tableView makeViewWithIdentifier:@"BranchCell" owner:self];
    if (!cell) {
        cell = [[TGBranchCellView alloc] initWithFrame:NSMakeRect(0, 0, tableColumn.width, 46)];
        cell.identifier = @"BranchCell";
        NSTextField *text = [NSTextField labelWithString:@""];
        text.frame = NSMakeRect(26, 24, tableColumn.width - 30, 18);
        text.autoresizingMask = NSViewWidthSizable;
        text.lineBreakMode = NSLineBreakByTruncatingMiddle;
        cell.textField = text;
        [cell addSubview:text];
        cell.timeLabel = [NSTextField labelWithString:@""];
        cell.timeLabel.frame = NSMakeRect(26, 5, tableColumn.width - 30, 16);
        cell.timeLabel.autoresizingMask = NSViewWidthSizable;
        cell.timeLabel.font = [NSFont systemFontOfSize:10];
        [cell addSubview:cell.timeLabel];
        NSView *dot = [[NSView alloc] initWithFrame:NSMakeRect(9, 29, 9, 9)];
        dot.wantsLayer = YES;
        dot.layer.cornerRadius = 4.5;
        cell.dot = dot;
        [cell addSubview:dot];
    }
    TGRef *ref = self.model.refs[(NSUInteger)row];
    NSTextField *text = cell.textField;
    NSView *dot = cell.dot;
    BOOL newest = ref.kind<=TGRefKindRemote && ref.commitTimestamp && [ref.commitTimestamp isEqualToNumber:self.model.latestRefTimestamp];
    cell.timeLabel.stringValue = [TGCommitDate(ref.commitTimestamp) stringByAppendingString:newest ? @" · 最新" : @""];
    cell.timeLabel.textColor = newest ? [NSColor systemBlueColor] : [NSColor secondaryLabelColor];
    cell.toolTip = [NSString stringWithFormat:@"%@\n%@\n提交时间：%@（本机时区）%@", ref.name, ref.oid, TGCommitDate(ref.commitTimestamp), newest ? @"\n按提交时间最新；代码包含关系请查看分支比较。" : @""];
    text.stringValue = ref.name;
    text.textColor = ref.kind == TGRefKindLocal ? [NSColor labelColor] : [NSColor secondaryLabelColor];
    dot.layer.backgroundColor = [self.graphView colorForRef:ref].CGColor;
    if (ref.kind==TGRefKindLocal && [ref.name isEqualToString:self.model.currentRefName]) {
        dot.layer.backgroundColor = [NSColor systemRedColor].CGColor;
        text.font = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];
    } else {
        text.font = [NSFont systemFontOfSize:12 weight:NSFontWeightRegular];
    }
    return cell;
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification {
    if (notification.object != self.branchTable) return;
    NSInteger row = self.branchTable.selectedRow;
    if (row < 0 || row >= (NSInteger)self.model.refs.count) return;
    TGCommit *commit = self.graphView.model.commitByOID[self.model.refs[row].oid];
    if (!commit) {
        self.statusLabel.stringValue = @"该提交不在当前加载的历史中";
        self.graphView.selectedRow = NSNotFound;
        self.graphView.rememberedSelectionOID = nil;
        [self.graphView setNeedsDisplay:YES];
        self.commitDetail.stringValue = @"该分支不在当前视图的加载范围内。可切换到分支关系图，或刷新仓库。";
        return;
    }
    self.statusLabel.stringValue = @"本地引用时间 · Fetch 更新远程";
    self.graphView.selectedRow = commit.row;
    self.graphView.secondarySelectedRow = NSNotFound;
    NSRect box = self.graphView.graphOnly ? [self.graphView revisionRectForOID:commit.oid] : [self.graphView boxForCommit:commit];
    [self.graphView scrollRectToVisible:NSInsetRect(box, -20, -20)];
    [self.graphView setNeedsDisplay:YES];
    [self graphCanvasDidSelectCommit:commit];
}

- (void)graphCanvasDidSelectCommit:(TGCommit *)commit {
    NSString *refs = commit.refs.count > 0 ? [[commit.refs valueForKey:@"name"] componentsJoinedByString:@", "] : @"No branch label";
    self.commitDetail.stringValue = [NSString stringWithFormat:@"%@\n%@  ·  %@\n提交时间：%@（本机时区） ·  %@", commit.message.length?commit.message:commit.subject, commit.shortOID, commit.author, commit.date, refs];
}

@end

#include "TGRevisionBrowser.inc"
#include "TGFileCompare.inc"
#include "TGCommitLog.inc"
#include "TGGraphTools.inc"

static int TeaGitSelfTest(NSString *path) {
    TGRepositoryService *service = [[TGRepositoryService alloc] initWithPath:path];
    NSError *error = nil;
    TGGraphModel *model = [service loadModelWithError:&error];
    if (!model) {
        fprintf(stderr, "TeaGit self-test failed: %s\n", error.localizedDescription.UTF8String ?: "unknown error");
        return 1;
    }
    [NSApplication sharedApplication];
    TGRevisionLayout *layout = [[TGRevisionLayout alloc] initWithModel:model contentWidth:900];
    if (layout.errorMessage) {
        fprintf(stderr, "TeaGit layout self-test failed: %s\n", layout.errorMessage.UTF8String);
        return 1;
    }
    printf("TeaGit self-test\n");
    printf("bundled relationship layout: %lu nodes, %lu edges\n", (unsigned long)layout.nodeRects.count, (unsigned long)layout.edgePaths.count);
    printf("repository: %s\n", path.UTF8String);
    printf("commits: %lu\n", (unsigned long)model.commits.count);
    printf("refs: %lu\n", (unsigned long)model.refs.count);
    printf("current branch: %s\n", model.currentRefName.length ? model.currentRefName.UTF8String : "(detached HEAD)");
    NSUInteger edgeCount = 0;
    for (TGCommit *commit in model.commits) {
        for (NSString *parent in commit.parents) {
            if (model.commitByOID[parent]) edgeCount += 1;
        }
    }
    printf("graph edges: %lu\n", (unsigned long)edgeCount);
    for (TGRef *ref in model.refs) {
        printf("  %-36s %s\n", ref.name.UTF8String, ref.kind == TGRefKindLocal ? "local" : "remote");
    }
    if (model.refs.count >= 2) {
        TGRef *a = model.refs[0];
        TGRef *b = model.refs[1];
        TGComparison *comparison = [service compareRef:a.fullName?:a.name withRef:b.fullName?:b.name error:&error];
        if (comparison) printf("comparison: %s — %s\n", comparison.summary.UTF8String, comparison.detail.UTF8String);
    }
    return 0;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc >= 3 && strcmp(argv[1], "--self-test") == 0) {
            return TeaGitSelfTest([NSString stringWithUTF8String:argv[2]]);
        }

        NSApplication *application = [NSApplication sharedApplication];
        application.activationPolicy = NSApplicationActivationPolicyRegular;
        TGAppDelegate *delegate = [[TGAppDelegate alloc] init];
        application.delegate = delegate;
        [application run];
    }
    return 0;
}
