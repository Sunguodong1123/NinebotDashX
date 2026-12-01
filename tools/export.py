"""Export the Firefly artwork and text geometry for Android. Requires macOS, Xcode, and libpng."""
import json, os, plistlib, platform, shutil, subprocess, tempfile
from pathlib import Path
from bindings import bind


root = Path(__file__).resolve().parents[1]
src = root / 'ios/NinebotDashX'
assets = root / 'android/app/src/main/assets'
assets.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory() as temporary:
    tmp = Path(temporary)
    bundle = tmp / 'Export.app/Contents'
    exe = bundle / 'MacOS/Export'
    exe.parent.mkdir(parents=True)
    res = bundle / 'Resources'
    res.mkdir()
    for png in src.glob('Assets.xcassets/firefly*.imageset/*.png'):
        shutil.copy(png, res)
    (bundle/'Info.plist').write_bytes(plistlib.dumps(dict(CFBundleIdentifier='app.ninebot.export',CFBundleName='Export',CFBundleExecutable='Export',CFBundlePackageType='APPL')))
    theme = (src/'DashboardThemes.swift').read_text()
    marker = 'guard width > 0, height > 0, !text.isEmpty else { return }'
    theme = theme.replace(marker, '''if recordLayout {
            var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0
            color.getRed(&r,green:&g,blue:&b,alpha:&a)
            let ink = [a,r,g,b].map { String(format:"%02x", Int(($0*255).rounded())) }.joined()
            slots.append([text,Double(x),Double(y),Double(width),Double(height),ink,align == .center ? 1 : align == .right ? 2 : 0,italic,weight.rawValue,outline])
        }
        return
        '''+marker)
    # Keep one text rectangle for values whose digit width varies with telemetry.
    marker='let text = MotorPowerGauge.display(meter.watts)'
    theme=theme.replace(marker, 'type("{power}",x,y,width,height,color,align);return\n        '+marker)
    (tmp/'DashboardThemes.swift').write_text(theme)
    sdk = subprocess.check_output(['xcrun','--sdk','macosx','--show-sdk-path'],text=True).strip()
    libs='DashCanvas DashboardRenderer TelemetryModels StockVehicleTelemetry VehicleBLEFrame Localization VehicleNavigationPolicy ThemeResources RideRoute NavigationHUD PhoneMapCapture'.split()
    theme_sources = sorted((src/'NinebotThemes').glob('*.swift'))
    subprocess.run(['xcrun','swiftc','-suppress-warnings','-O','-target', platform.machine()+'-apple-ios17.0-macabi','-sdk',sdk,'-F',sdk+'/System/iOSSupport/System/Library/Frameworks','-I',sdk+'/System/iOSSupport/usr/include','-L',sdk+'/System/iOSSupport/usr/lib','-module-cache-path',str(tmp/'cache'),*(str(src/(l+'.swift')) for l in libs),*map(str,theme_sources),str(tmp/'DashboardThemes.swift'),str(root/'tools/main.swift'),'-o',str(exe)],check=True)
    subprocess.run([str(exe),str(tmp)],check=True)
    prefix=subprocess.check_output(['brew','--prefix','libpng'],text=True).strip()
    layer=tmp/'layer'
    subprocess.run(['cc','-O2','-I'+prefix+'/include','-L'+prefix+'/lib',str(root/'tools/layer.c'),'-lpng','-o',str(layer)],check=True)
    for original in sorted(tmp.glob('*_base.png')):
        theme=original.stem.split('_')[0]

        dest=assets/theme
        dest.mkdir(exist_ok=True)
        shutil.copy(original,dest/'base.png')
        layers={}
        for frame in sorted(tmp.glob(theme+'_*.png')):
            key=frame.stem.split('_',1)[1]
            if key=='base': continue
            position=subprocess.check_output([layer,original,frame,dest/(key+'.png')],text=True)
            if position:
                layers[key]=list(map(int,position.split()))
        (dest/'layers.json').write_text(json.dumps(layers))
        shutil.copy(tmp/(theme+'.json'),dest/'text.json')
        bind(dest/"text.json")
