import re, glob
m='android/app/src/main/AndroidManifest.xml'
s=open(m,encoding='utf-8').read()
perms=''.join(f'<uses-permission android:name="android.permission.{p}"/>\n' for p in ['READ_MEDIA_AUDIO','WAKE_LOCK','FOREGROUND_SERVICE','FOREGROUND_SERVICE_MEDIA_PLAYBACK','INTERNET','POST_NOTIFICATIONS'])
perms+='<uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32"/>\n'
s=s.replace('<application',perms+'<application',1)
s=re.sub(r'android:label="[^"]*"','android:label="صدى"',s,1)
extra='''<service android:name="com.ryanheise.audioservice.AudioService" android:foregroundServiceType="mediaPlayback" android:exported="true"><intent-filter><action android:name="android.media.browse.MediaBrowserService"/></intent-filter></service>
<receiver android:name="com.ryanheise.audioservice.MediaButtonReceiver" android:exported="true"><intent-filter><action android:name="android.intent.action.MEDIA_BUTTON"/></intent-filter></receiver>
<meta-data android:name="com.google.android.gms.ads.APPLICATION_ID" android:value="ca-app-pub-5194016566052034~3607049309"/>
</application>'''
s=s.replace('</application>',extra,1)
open(m,'w',encoding='utf-8').write(s)
for k in glob.glob('android/app/src/main/kotlin/**/MainActivity.kt',recursive=True):
    pkg=re.search(r'package\s+([\w.]+)',open(k).read()).group(1)
    open(k,'w').write(f'package {pkg}\n\nimport com.ryanheise.audioservice.AudioServiceActivity\n\nclass MainActivity : AudioServiceActivity()\n')
g='android/settings.gradle'
s=open(g).read()
s=re.sub(r'(com\.android\.application"\s+version\s+")[^"]+',r'\g<1>8.1.0',s)
s=re.sub(r'(org\.jetbrains\.kotlin\.android"\s+version\s+")[^"]+',r'\g<1>1.9.24',s)
open(g,'w').write(s)
w='android/gradle/wrapper/gradle-wrapper.properties'
s=open(w).read()
s=re.sub(r'gradle-[\d.]+-(all|bin)\.zip','gradle-8.3-all.zip',s)
open(w,'w').write(s)
