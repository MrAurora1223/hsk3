#!/usr/bin/env python3
"""Thêm target widget HSK3Widget (WidgetKit) vào ios/App/App.xcodeproj do `npx cap add ios` sinh ra.
Chạy trong CI sau `npx cap sync ios`. Chỉ dùng thư viện chuẩn của Python.
- chép ios-app/widget/* → ios/App/HSK3Widget/
- thêm PBXFileReference/Group/BuildFile/BuildPhase/NativeTarget/ConfigurationList
- nhúng HSK3Widget.appex vào App.app/PlugIns (Embed Foundation Extensions) + phụ thuộc target
"""
import os, re, shutil, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))      # ios-app
SRC = os.path.join(ROOT, 'widget')
APPDIR = os.path.join(ROOT, 'ios', 'App')
PBX = os.path.join(APPDIR, 'App.xcodeproj', 'project.pbxproj')
NAME = 'HSK3Widget'
BUNDLE = 'com.chung.hsk3.HSK3Widget'

s = open(PBX, encoding='utf-8').read()
if NAME + '.appex' in s:
    print('widget đã có trong project'); sys.exit(0)

dst = os.path.join(APPDIR, NAME)
os.makedirs(dst, exist_ok=True)
for f in ('HSK3Widget.swift', 'Info.plist', 'widgetdata.json'):
    shutil.copy(os.path.join(SRC, f), os.path.join(dst, f))

ID = lambda n: 'A15C0DE%017X' % n          # 24 ký tự hex cố định
I = {k: ID(i + 1) for i, k in enumerate([
    'appex', 'swift', 'plist', 'json', 'group', 'bf_swift', 'bf_json', 'bf_appex',
    'ph_src', 'ph_fw', 'ph_res', 'ph_embed', 'target', 'cfglist', 'cfg_dbg', 'cfg_rel', 'proxy', 'dep'])}

def find(pattern, what):
    m = re.search(pattern, s, re.S)
    if not m: sys.exit('không tìm thấy ' + what)
    return m.group(1)

app_target = find(r'(\w{24}) /\* App \*/ = \{\s*isa = PBXNativeTarget;', 'target App')
project_obj = find(r'(\w{24}) /\* Project object \*/', 'Project object')
main_group = find(r'mainGroup = (\w{24});', 'mainGroup')
products = find(r'productRefGroup = (\w{24})', 'productRefGroup')
# cấu hình phiên bản của App để widget khớp (iOS bắt buộc extension cùng phiên bản)
mv = re.search(r'MARKETING_VERSION = ([^;]+);', s); mv = mv.group(1) if mv else '1.0'
cv = re.search(r'CURRENT_PROJECT_VERSION = ([^;]+);', s); cv = cv.group(1) if cv else '1'

def add_section(section, text):
    global s
    end = '/* End %s section */' % section
    if end in s:
        s = s.replace(end, text + end, 1)
    else:  # section chưa có: thêm trước PBXFileReference... đặt trước '/* Begin PBXFileReference section */'
        anchor = '/* Begin PBXFileReference section */'
        s = s.replace(anchor, '/* Begin %s section */\n%s/* End %s section */\n\n%s' % (section, text, section, anchor), 1)

T = '\t\t'
add_section('PBXBuildFile',
    T + '%s /* HSK3Widget.swift in Sources */ = {isa = PBXBuildFile; fileRef = %s /* HSK3Widget.swift */; };\n' % (I['bf_swift'], I['swift']) +
    T + '%s /* widgetdata.json in Resources */ = {isa = PBXBuildFile; fileRef = %s /* widgetdata.json */; };\n' % (I['bf_json'], I['json']) +
    T + '%s /* HSK3Widget.appex in Embed Foundation Extensions */ = {isa = PBXBuildFile; fileRef = %s /* HSK3Widget.appex */; settings = {ATTRIBUTES = (RemoveHeadersOnCopy, ); }; };\n' % (I['bf_appex'], I['appex']))
add_section('PBXFileReference',
    T + '%s /* HSK3Widget.appex */ = {isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = HSK3Widget.appex; sourceTree = BUILT_PRODUCTS_DIR; };\n' % I['appex'] +
    T + '%s /* HSK3Widget.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = HSK3Widget.swift; sourceTree = "<group>"; };\n' % I['swift'] +
    T + '%s /* Info.plist */ = {isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>"; };\n' % I['plist'] +
    T + '%s /* widgetdata.json */ = {isa = PBXFileReference; lastKnownFileType = text.json; path = widgetdata.json; sourceTree = "<group>"; };\n' % I['json'])
add_section('PBXContainerItemProxy',
    T + '%s /* PBXContainerItemProxy */ = {\n\t\t\tisa = PBXContainerItemProxy;\n\t\t\tcontainerPortal = %s /* Project object */;\n\t\t\tproxyType = 1;\n\t\t\tremoteGlobalIDString = %s;\n\t\t\tremoteInfo = HSK3Widget;\n\t\t};\n' % (I['proxy'], project_obj, I['target']))
add_section('PBXTargetDependency',
    T + '%s /* PBXTargetDependency */ = {\n\t\t\tisa = PBXTargetDependency;\n\t\t\ttarget = %s /* HSK3Widget */;\n\t\t\ttargetProxy = %s /* PBXContainerItemProxy */;\n\t\t};\n' % (I['dep'], I['target'], I['proxy']))
add_section('PBXCopyFilesBuildPhase',
    T + '%s /* Embed Foundation Extensions */ = {\n\t\t\tisa = PBXCopyFilesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tdstPath = "";\n\t\t\tdstSubfolderSpec = 13;\n\t\t\tfiles = (\n\t\t\t\t%s /* HSK3Widget.appex in Embed Foundation Extensions */,\n\t\t\t);\n\t\t\tname = "Embed Foundation Extensions";\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t};\n' % (I['ph_embed'], I['bf_appex']))
add_section('PBXFrameworksBuildPhase',
    T + '%s /* Frameworks */ = {\n\t\t\tisa = PBXFrameworksBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t};\n' % I['ph_fw'])
add_section('PBXResourcesBuildPhase',
    T + '%s /* Resources */ = {\n\t\t\tisa = PBXResourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n\t\t\t\t%s /* widgetdata.json in Resources */,\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t};\n' % (I['ph_res'], I['bf_json']))
add_section('PBXSourcesBuildPhase',
    T + '%s /* Sources */ = {\n\t\t\tisa = PBXSourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n\t\t\t\t%s /* HSK3Widget.swift in Sources */,\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t};\n' % (I['ph_src'], I['bf_swift']))
add_section('PBXGroup',
    T + '%s /* HSK3Widget */ = {\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n\t\t\t\t%s /* HSK3Widget.swift */,\n\t\t\t\t%s /* widgetdata.json */,\n\t\t\t\t%s /* Info.plist */,\n\t\t\t);\n\t\t\tpath = HSK3Widget;\n\t\t\tsourceTree = "<group>";\n\t\t};\n' % (I['group'], I['swift'], I['json'], I['plist']))
add_section('PBXNativeTarget',
    T + '%s /* HSK3Widget */ = {\n\t\t\tisa = PBXNativeTarget;\n\t\t\tbuildConfigurationList = %s /* Build configuration list for PBXNativeTarget "HSK3Widget" */;\n\t\t\tbuildPhases = (\n\t\t\t\t%s /* Sources */,\n\t\t\t\t%s /* Frameworks */,\n\t\t\t\t%s /* Resources */,\n\t\t\t);\n\t\t\tbuildRules = (\n\t\t\t);\n\t\t\tdependencies = (\n\t\t\t);\n\t\t\tname = HSK3Widget;\n\t\t\tproductName = HSK3Widget;\n\t\t\tproductReference = %s /* HSK3Widget.appex */;\n\t\t\tproductType = "com.apple.product-type.app-extension";\n\t\t};\n'
    % (I['target'], I['cfglist'], I['ph_src'], I['ph_fw'], I['ph_res'], I['appex']))

def cfg(idk, name, extra):
    return (T + '%s /* %s */ = {\n\t\t\tisa = XCBuildConfiguration;\n\t\t\tbuildSettings = {\n' % (I[idk], name) +
            ''.join('\t\t\t\t%s = %s;\n' % kv for kv in [
                ('ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME', 'AccentColor'),
                ('CODE_SIGN_STYLE', 'Automatic'),
                ('CURRENT_PROJECT_VERSION', cv),
                ('GENERATE_INFOPLIST_FILE', 'NO'),
                ('INFOPLIST_FILE', 'HSK3Widget/Info.plist'),
                ('IPHONEOS_DEPLOYMENT_TARGET', '17.0'),
                ('LD_RUNPATH_SEARCH_PATHS', '"$(inherited) @executable_path/Frameworks @executable_path/../../Frameworks"'),
                ('MARKETING_VERSION', mv),
                ('PRODUCT_BUNDLE_IDENTIFIER', BUNDLE),
                ('PRODUCT_NAME', '"$(TARGET_NAME)"'),
                ('SDKROOT', 'iphoneos'),
                ('SKIP_INSTALL', 'YES'),
                ('SWIFT_EMIT_LOC_STRINGS', 'YES'),
                ('SWIFT_VERSION', '5.0'),
                ('TARGETED_DEVICE_FAMILY', '"1,2"'),
            ] + extra) +
            '\t\t\t};\n\t\t\tname = %s;\n\t\t};\n' % name)
add_section('XCBuildConfiguration',
    cfg('cfg_dbg', 'Debug', [('SWIFT_ACTIVE_COMPILATION_CONDITIONS', '"DEBUG $(inherited)"'), ('SWIFT_OPTIMIZATION_LEVEL', '"-Onone"')]) +
    cfg('cfg_rel', 'Release', [('SWIFT_COMPILATION_MODE', 'wholemodule'), ('VALIDATE_PRODUCT', 'YES')]))
add_section('XCConfigurationList',
    T + '%s /* Build configuration list for PBXNativeTarget "HSK3Widget" */ = {\n\t\t\tisa = XCConfigurationList;\n\t\t\tbuildConfigurations = (\n\t\t\t\t%s /* Debug */,\n\t\t\t\t%s /* Release */,\n\t\t\t);\n\t\t\tdefaultConfigurationIsVisible = 0;\n\t\t\tdefaultConfigurationName = Release;\n\t\t};\n' % (I['cfglist'], I['cfg_dbg'], I['cfg_rel']))

def append_list(obj_id, key, item):
    """thêm item vào danh sách `key = ( ... );` của object obj_id"""
    global s
    m = re.search(re.escape(obj_id) + r'(?: /\*[^*]*\*/)? = \{', s)
    if not m: sys.exit('không thấy object ' + obj_id)
    k = s.find(key + ' = (', m.end())
    if k < 0: sys.exit('không thấy %s trong %s' % (key, obj_id))
    close = s.find(');', k)
    s = s[:close] + '\t' + item + ',\n\t\t\t' + s[close:]

append_list(main_group, 'children', '%s /* HSK3Widget */' % I['group'])
append_list(products, 'children', '%s /* HSK3Widget.appex */' % I['appex'])
append_list(app_target, 'buildPhases', '%s /* Embed Foundation Extensions */' % I['ph_embed'])
append_list(app_target, 'dependencies', '%s /* PBXTargetDependency */' % I['dep'])
append_list(project_obj, 'targets', '%s /* HSK3Widget */' % I['target'])

open(PBX, 'w', encoding='utf-8').write(s)
print('đã thêm target HSK3Widget; App target %s, version %s (%s)' % (app_target, mv, cv))
