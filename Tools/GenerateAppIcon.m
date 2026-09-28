// TeaGit's original vector artwork. Regenerate every macOS icon size with make icon.
#import <Cocoa/Cocoa.h>

static CGColorRef Color(unsigned rgb, CGFloat alpha) {
    CGFloat values[]={(rgb>>16)/255.0,((rgb>>8)&255)/255.0,(rgb&255)/255.0,alpha};
    CGColorSpaceRef space=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGColorRef color=CGColorCreate(space,values);CGColorSpaceRelease(space);return color;
}
static void Fill(CGContextRef c,unsigned rgb,CGFloat alpha) {
    CGColorRef color=Color(rgb,alpha);CGContextSetFillColorWithColor(c,color);CGColorRelease(color);
}
static void Stroke(CGContextRef c,unsigned rgb,CGFloat alpha) {
    CGColorRef color=Color(rgb,alpha);CGContextSetStrokeColorWithColor(c,color);CGColorRelease(color);
}
static void Shadow(CGContextRef c,CGFloat x,CGFloat y,CGFloat blur,unsigned rgb,CGFloat alpha) {
    CGColorRef color=Color(rgb,alpha);CGContextSetShadowWithColor(c,CGSizeMake(x,y),blur,color);CGColorRelease(color);
}
static void Gradient(CGContextRef c,unsigned first,unsigned last,CGPoint start,CGPoint end) {
    CGColorRef a=Color(first,1),b=Color(last,1);CFArrayRef colors=CFArrayCreate(NULL,(const void *[]){a,b},2,&kCFTypeArrayCallBacks);
    CGColorSpaceRef space=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGGradientRef gradient=CGGradientCreateWithColors(space,colors,NULL);
    CGContextDrawLinearGradient(c,gradient,start,end,kCGGradientDrawsBeforeStartLocation|kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(gradient);CGColorSpaceRelease(space);CFRelease(colors);CGColorRelease(a);CGColorRelease(b);
}
static CGPathRef Tile(void) {
    // Continuous corners leave the standard macOS breathing room around the icon.
    CGMutablePathRef p=CGPathCreateMutable();
    CGPathMoveToPoint(p,NULL,310,64);CGPathAddLineToPoint(p,NULL,714,64);
    CGPathAddCurveToPoint(p,NULL,900,64,960,124,960,310);CGPathAddLineToPoint(p,NULL,960,714);
    CGPathAddCurveToPoint(p,NULL,960,900,900,960,714,960);CGPathAddLineToPoint(p,NULL,310,960);
    CGPathAddCurveToPoint(p,NULL,124,960,64,900,64,714);CGPathAddLineToPoint(p,NULL,64,310);
    CGPathAddCurveToPoint(p,NULL,64,124,124,64,310,64);CGPathCloseSubpath(p);return p;
}
static void DrawIcon(CGContextRef c) {
    CGPathRef tile=Tile();
    CGContextSaveGState(c);Shadow(c,0,-9,16,0x092E22,0.22);Fill(c,0x367B60,1);CGContextAddPath(c,tile);CGContextFillPath(c);CGContextRestoreGState(c);
    CGContextSaveGState(c);CGContextAddPath(c,tile);CGContextClip(c);
    Gradient(c,0x8BC4A6,0x246C53,CGPointMake(220,960),CGPointMake(750,64));CGContextRestoreGState(c);
    CGContextSaveGState(c);Stroke(c,0xFFFFFF,0.20);CGContextSetLineWidth(c,2);CGContextAddPath(c,tile);CGContextStrokePath(c);CGContextRestoreGState(c);CGPathRelease(tile);

    // A low saucer anchors the cup; shadows are part of the artwork, not a bitmap filter.
    CGContextSaveGState(c);Shadow(c,0,-19,30,0x103C2B,0.34);Fill(c,0xDCE8DB,1);
    CGContextFillEllipseInRect(c,CGRectMake(206,253,604,107));CGContextRestoreGState(c);
    CGContextSaveGState(c);CGContextAddEllipseInRect(c,CGRectMake(206,265,604,100));CGContextClip(c);
    Gradient(c,0xFFFEF2,0xDAE7D8,CGPointMake(508,370),CGPointMake(508,265));CGContextRestoreGState(c);
    Stroke(c,0xA6C5AD,0.60);CGContextSetLineWidth(c,3);CGContextStrokeEllipseInRect(c,CGRectMake(287,280,426,59));

    // Open handle, drawn behind the ceramic body.
    CGContextSaveGState(c);Shadow(c,3,-9,15,0x194E37,0.22);
    CGContextBeginPath(c);CGContextMoveToPoint(c,650,588);
    CGContextAddCurveToPoint(c,845,641,854,381,649,383);
    CGContextAddLineToPoint(c,651,444);CGContextAddCurveToPoint(c,764,427,777,548,657,529);CGContextClosePath(c);
    Fill(c,0xF5F7E9,1);CGContextFillPath(c);CGContextRestoreGState(c);

    CGMutablePathRef cup=CGPathCreateMutable();CGPathMoveToPoint(cup,NULL,265,627);
    CGPathAddCurveToPoint(cup,NULL,277,476,274,329,452,318);
    CGPathAddCurveToPoint(cup,NULL,620,305,659,424,680,627);CGPathCloseSubpath(cup);
    CGContextSaveGState(c);Shadow(c,0,-12,19,0x264F38,0.25);Fill(c,0xEEF2E4,1);CGContextAddPath(c,cup);CGContextFillPath(c);CGContextRestoreGState(c);
    CGContextSaveGState(c);CGContextAddPath(c,cup);CGContextClip(c);
    Gradient(c,0xFFFFF4,0xDDE9D7,CGPointMake(304,563),CGPointMake(688,381));CGContextRestoreGState(c);CGPathRelease(cup);
    // Wide rim and tea surface remain recognizable even at 32 pixels.
    Fill(c,0xFFFEF2,1);CGContextFillEllipseInRect(c,CGRectMake(265,580,415,94));
    CGContextSaveGState(c);CGContextAddEllipseInRect(c,CGRectMake(284,591,377,66));CGContextClip(c);
    Gradient(c,0x486D35,0x9EAD56,CGPointMake(472,659),CGPointMake(472,588));CGContextRestoreGState(c);
    Stroke(c,0xD6DFBD,0.8);CGContextSetLineWidth(c,3);CGContextStrokeEllipseInRect(c,CGRectMake(284,591,377,66));
    Stroke(c,0xFFFFFF,0.75);CGContextSetLineWidth(c,7);CGContextSetLineCap(c,kCGLineCapRound);
    CGContextBeginPath(c);CGContextMoveToPoint(c,300,582);CGContextAddCurveToPoint(c,318,467,324,394,378,365);CGContextStrokePath(c);

    // Small tea-leaf emblem on the front of the cup.
    Fill(c,0x528B62,1);CGContextBeginPath(c);CGContextMoveToPoint(c,454,418);
    CGContextAddCurveToPoint(c,421,458,450,505,505,523);
    CGContextAddCurveToPoint(c,516,469,500,425,454,418);CGContextFillPath(c);
    Stroke(c,0xEFF4E3,0.9);CGContextSetLineWidth(c,4);CGContextBeginPath(c);CGContextMoveToPoint(c,453,415);CGContextAddCurveToPoint(c,468,439,482,464,494,494);CGContextStrokePath(c);

    // Steam: rounded, generous curves with no tiny detail to disappear in the Dock.
    Stroke(c,0xF6FFED,0.82);CGContextSetLineWidth(c,16);
    CGContextBeginPath(c);CGContextMoveToPoint(c,416,714);
    CGContextAddCurveToPoint(c,458,765,384,772,425,828);CGContextStrokePath(c);
    Stroke(c,0xF6FFED,0.94);CGContextSetLineWidth(c,18);
    CGContextBeginPath(c);CGContextMoveToPoint(c,521,719);
    CGContextAddCurveToPoint(c,570,779,483,792,532,866);CGContextStrokePath(c);
}
static BOOL WritePNG(NSString *path,NSInteger pixels) {
    NSBitmapImageRep *bitmap=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:pixels pixelsHigh:pixels bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    NSGraphicsContext *context=[NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];if(!context)return NO;
    CGContextRef c=context.CGContext;CGContextScaleCTM(c,pixels/1024.0,pixels/1024.0);DrawIcon(c);[context flushGraphics];
    return [[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES];
}
int main(int argc,const char *argv[]) {
    @autoreleasepool {
        if(argc!=3){fprintf(stderr,"Usage: GenerateAppIcon iconset-directory preview.png\n");return 2;}
        NSString *iconset=@(argv[1]),*preview=@(argv[2]);NSError *error=nil;
        if(![NSFileManager.defaultManager createDirectoryAtPath:iconset withIntermediateDirectories:YES attributes:nil error:&error]){NSLog(@"%@",error);return 1;}
        for(NSNumber *number in @[@16,@32,@128,@256,@512]) {
            NSInteger size=number.integerValue;
            for(NSInteger scale=1;scale<=2;scale++) {
                NSString *name=[NSString stringWithFormat:@"icon_%ldx%ld%@.png",(long)size,(long)size,scale==2?@"@2x":@""];
                if(!WritePNG([iconset stringByAppendingPathComponent:name],size*scale))return 1;
            }
        }
        return WritePNG(preview,1024)?0:1;
    }
}
