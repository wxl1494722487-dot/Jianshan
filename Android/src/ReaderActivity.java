package org.jianshan.reader.open;

import android.app.*;
import android.os.*;
import android.content.*;
import android.database.Cursor;
import android.provider.OpenableColumns;
import android.graphics.*;
import android.net.Uri;
import android.view.*;
import android.webkit.*;
import android.util.AtomicFile;
import android.annotation.SuppressLint;
import java.io.*;
import java.net.*;
import java.nio.charset.*;
import java.util.*;
import java.util.concurrent.*;
import org.json.*;

public final class ReaderActivity extends Activity {
    static final String HOST="appassets.androidplatform.net";
    final ExecutorService net=Executors.newFixedThreadPool(7),searchNet=Executors.newFixedThreadPool(24),disk=Executors.newSingleThreadExecutor();
    final ConcurrentHashMap<String,byte[]> answers=new ConcurrentHashMap<>();
    android.widget.FrameLayout root;
    WebView view;
    String userAgent;
    int pending=-1;
    String kind;
    boolean pickingJSON;
    boolean live;
    @SuppressLint("SetJavaScriptEnabled")
    public void onCreate(Bundle state) {
        super.onCreate(state);
        view=new WebView(this);
        root=new android.widget.FrameLayout(this);
        root.addView(view,new android.widget.FrameLayout.LayoutParams(-1,-1));
        root.setBackgroundColor(Color.rgb(248,249,252));
        setContentView(root);
        view.setBackgroundColor(Color.rgb(248,249,252));
        root.setOnApplyWindowInsetsListener((v,in)->applyInsets(in));
        Window window=getWindow();
        window.addFlags(WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS);
        window.clearFlags(WindowManager.LayoutParams.FLAG_TRANSLUCENT_STATUS);
        window.setStatusBarColor(Color.TRANSPARENT);
        if(Build.VERSION.SDK_INT>=29)window.setStatusBarContrastEnforced(false);
        if(Build.VERSION.SDK_INT>=30)window.setDecorFitsSystemWindows(false);
        else {
            View decor=window.getDecorView();
            decor.setSystemUiVisibility(decor.getSystemUiVisibility()|View.SYSTEM_UI_FLAG_LAYOUT_STABLE|View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN);
        }
        setCutout(true);
        WebSettings w=view.getSettings();
        userAgent=w.getUserAgentString();
        w.setJavaScriptEnabled(true);w.setDomStorageEnabled(true);w.setAllowFileAccess(false);w.setAllowContentAccess(false);
        w.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        w.setSupportMultipleWindows(false);w.setTextZoom(100);
        view.setWebViewClient(new WebViewClient(){
            public boolean shouldOverrideUrlLoading(WebView v,WebResourceRequest req){return true;}
            public WebResourceResponse shouldInterceptRequest(WebView v,WebResourceRequest req){
                Uri uri=req.getUrl();
                if(HOST.equals(uri.getHost()) && "https".equals(uri.getScheme())) {
                    try {
                        String p=uri.getPath().substring(1);
                        if(p.matches("reply/[0-9]+")) {
                            byte[] b=answers.remove(p.substring(6));
                            if(b!=null)return local("text/plain",new ByteArrayInputStream(b));
                        } else if(p.startsWith("data/")){
                            File f=file(p.substring(5));
                            return local(p.endsWith(".jpg")?"image/jpeg":p.endsWith(".ttf")?"font/ttf":p.endsWith(".otf")?"font/otf":"text/plain",new FileInputStream(f));
                        } else if(!p.contains("..") && p.matches("[A-Za-z0-9_./-]+")){
                            String mime=p.endsWith(".html")?"text/html":p.endsWith(".css")?"text/css":p.endsWith(".js")?"application/javascript":p.endsWith(".png")?"image/png":p.endsWith(".jpg")?"image/jpeg":p.endsWith(".otf")?"font/otf":p.endsWith(".ttf")?"font/ttf":"application/json";
                            return local(mime,getAssets().open(p));
                        }
                    } catch(Exception ignored){}
                }
                return new WebResourceResponse("text/plain","utf-8",404,"Not Found",Collections.emptyMap(),new ByteArrayInputStream(new byte[0]));
            }
            public void onPageFinished(WebView v,String url){live=true;lastSafeArea="";root.requestApplyInsets();event("window.life&&life(true)");}
        });
        view.addJavascriptInterface(new Port(),"ReaderHost");
        view.loadUrl("https://"+HOST+"/index.html");
    }
    boolean extendCutout;
    String lastSafeArea="";
    void publishSafeArea(int left,int top,int right,int bottom){
        String pixels=left+","+top+","+right+","+bottom;
        if(!live||pixels.equals(lastSafeArea))return;
        lastSafeArea=pixels;
        event("window.readerInsets&&readerInsets("+pixels+")");
    }
    WindowInsets applyInsets(WindowInsets in){
        int l=0,t=0,r=0,b=0;
        if(Build.VERSION.SDK_INT>=28&&extendCutout){
            DisplayCutout cut=in.getDisplayCutout();
            if(cut==null&&root.getRootWindowInsets()!=null)cut=root.getRootWindowInsets().getDisplayCutout();
            if(cut!=null){
                l=cut.getSafeInsetLeft();t=cut.getSafeInsetTop();
                r=cut.getSafeInsetRight();b=cut.getSafeInsetBottom();
            }
        }
        if(Build.VERSION.SDK_INT>=30){
            // Paint the page under the cutout, but reserve navigation, IME and caption bars.
            int types=WindowInsets.Type.navigationBars()|WindowInsets.Type.captionBar()|WindowInsets.Type.ime();
            if(!extendCutout)types|=WindowInsets.Type.displayCutout();
            if(!hideStatus){
                android.graphics.Insets status=in.getInsetsIgnoringVisibility(WindowInsets.Type.statusBars());
                t=Math.max(t,status.top);l=Math.max(l,status.left);r=Math.max(r,status.right);
            }
            android.graphics.Insets p=in.getInsets(types);
            root.setPadding(p.left,p.top,p.right,p.bottom);
            publishSafeArea(Math.max(0,l-p.left),Math.max(0,t-p.top),Math.max(0,r-p.right),Math.max(0,b-p.bottom));
            return WindowInsets.CONSUMED;
        }
        root.setPadding(0,0,0,0);
        if(!hideStatus)t=Math.max(t,Math.max(in.getStableInsetTop(),in.getSystemWindowInsetTop()));
        publishSafeArea(l,t,r,b);
        return in;
    }
    void setCutout(boolean extend){
        if(Build.VERSION.SDK_INT<28||extendCutout==extend)return;
        extendCutout=extend;
        Window window=getWindow();
        WindowManager.LayoutParams params=window.getAttributes();
        params.layoutInDisplayCutoutMode=!extend?WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_DEFAULT:
            Build.VERSION.SDK_INT>=30?WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS:
            WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
        window.setAttributes(params);
        if(!extend)publishSafeArea(0,0,0,0);
        root.requestApplyInsets();
    }
    WebResourceResponse local(String mime,InputStream s){
        return new WebResourceResponse(mime,mime.startsWith("text/")||mime.contains("javascript")||mime.contains("json")?"utf-8":null,200,"OK",Collections.singletonMap("Cache-Control","no-store"),s);
    }
    boolean pageKeys=false;
    boolean hideStatus;
    void applyStatusBar(){
        Window window=getWindow();
        if(Build.VERSION.SDK_INT>=30){
            WindowInsetsController bars=window.getInsetsController();
            if(bars==null)return;
            if(hideStatus){
                bars.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
                bars.hide(WindowInsets.Type.statusBars());
            }else{
                bars.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_DEFAULT);
                bars.show(WindowInsets.Type.statusBars());
            }
        }else{
            View decor=window.getDecorView();
            int mask=View.SYSTEM_UI_FLAG_FULLSCREEN|View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY;
            if(hideStatus)window.addFlags(WindowManager.LayoutParams.FLAG_FULLSCREEN);
            else window.clearFlags(WindowManager.LayoutParams.FLAG_FULLSCREEN);
            int flags=decor.getSystemUiVisibility();
            decor.setSystemUiVisibility(hideStatus?flags|mask:flags&~mask);
        }
        root.requestApplyInsets();
    }
    @Override public void onWindowFocusChanged(boolean focused){
        super.onWindowFocusChanged(focused);
        if(focused&&root!=null)root.post(this::applyStatusBar);
    }
    String windowTheme="";
    int heldKey=-1;
    @Override public boolean dispatchKeyEvent(KeyEvent e){
        int key=e.getKeyCode();
        if(key==KeyEvent.KEYCODE_VOLUME_UP||key==KeyEvent.KEYCODE_VOLUME_DOWN){
            if(e.getAction()==KeyEvent.ACTION_UP && heldKey==key){heldKey=-1;return true;}
            if(pageKeys && live && e.getAction()==KeyEvent.ACTION_DOWN){
                if(e.getRepeatCount()==0){
                    heldKey=key;
                    event(key==KeyEvent.KEYCODE_VOLUME_DOWN?"volumeTurn(1)":"volumeTurn(-1)");
                }
                return true;
            }
        }
        return super.dispatchKeyEvent(e);
    }
    void event(String code){runOnUiThread(()->{if(view!=null && live)view.evaluateJavascript(code,null);});}
    @Override protected void onPause(){event("window.life&&life(false)");super.onPause();}
    @Override protected void onResume(){super.onResume();root.post(this::applyStatusBar);event("window.life&&life(true)");}
    @Override public void onBackPressed(){
        if(!live){super.onBackPressed();return;}
        view.evaluateJavascript("window.backPress?backPress():false",r->{if(!"true".equals(r))moveTaskToBack(true);});
    }
    @Override protected void onDestroy(){live=false;net.shutdownNow();searchNet.shutdownNow();disk.shutdown();if(view!=null)view.destroy();view=null;super.onDestroy();}
    File file(String name)throws IOException{
        if(!name.matches("[A-Za-z0-9_-]{1,110}\\.(txt|jpg|json|ttf|otf)"))throw new IOException("文件名无效");
        return new File(getFilesDir(),name);
    }
    void save(String key,byte[] bytes)throws IOException{
        AtomicFile f=new AtomicFile(file(key));FileOutputStream stream=f.startWrite();
        try{stream.write(bytes);f.finishWrite(stream);}catch(IOException e){f.failWrite(stream);throw e;}
    }
    void reply(int id,String value,String err){
        String text=value==null?"":value;
        boolean large=text.length()>60000;
        if(large)answers.put(""+id,text.getBytes(StandardCharsets.UTF_8));
        event("window.receive&&receive("+id+","+JSONObject.quote(large?"":text)+","+JSONObject.quote(err==null?"":err)+","+large+")");
    }
    String decode(byte[] data){
        if(data.length>1&&((data[0]==-1&&data[1]==-2)||(data[0]==-2&&data[1]==-1)))return new String(data,StandardCharsets.UTF_16);
        try{return StandardCharsets.UTF_8.newDecoder().decode(java.nio.ByteBuffer.wrap(data)).toString();}
        catch(Exception e){return new String(data,Charset.forName("GB18030"));}
    }
    static byte[] bytes(InputStream input,int limit)throws IOException{
        if(input==null)throw new IOException("无法读取文件");
        try(InputStream in=input;ByteArrayOutputStream out=new ByteArrayOutputStream()){
            byte[] block=new byte[16384];int n;
            while((n=in.read(block))!=-1){
                if(out.size()+n>limit)throw new IOException("文件过大，请换用较小的文件");
                out.write(block,0,n);
            }
            return out.toByteArray();
        }
    }
    static void verify(URL url)throws IOException{
        if(!url.getProtocol().equals("https") || url.getUserInfo()!=null || url.getHost().isEmpty() || (url.getPort()!=-1&&url.getPort()!=443))throw new IOException("仅支持 HTTPS");
        for(InetAddress ip:InetAddress.getAllByName(url.getHost())){
            if(ip.isSiteLocalAddress()||ip.isLinkLocalAddress()||ip.isAnyLocalAddress()||ip.isLoopbackAddress()||ip.isMulticastAddress()|| (ip instanceof Inet6Address&&(ip.getAddress()[0]&254)==252))throw new IOException("仅支持公开站点");
        }
    }
    byte[] fetch(JSONObject obj)throws Exception{
        URL url=new URL(obj.getString("url"));String post=obj.optString("post","");
        for(int i=0;i<5;i++){
            verify(url);
            HttpURLConnection c=(HttpURLConnection)url.openConnection();
            try {
                c.setInstanceFollowRedirects(false);
                boolean search=obj.optBoolean("search");
                c.setConnectTimeout(search?6500:11000);c.setReadTimeout(search?9000:20000);
                c.setRequestProperty("User-Agent",userAgent);
                c.setRequestProperty("Accept-Language","zh-CN,zh;q=0.9");
                if(!post.isEmpty()){
                    c.setRequestMethod("POST");c.setDoOutput(true);
                    c.setRequestProperty("Content-Type",post.trim().startsWith("{")?"application/json":"application/x-www-form-urlencoded");
                    try(OutputStream o=c.getOutputStream()){o.write(post.getBytes(StandardCharsets.UTF_8));}
                }
                int code=c.getResponseCode();
                if(code>=300&&code<400&&c.getHeaderField("Location")!=null){
                    url=new URL(url,c.getHeaderField("Location"));post="";continue;
                }
                if(code<200||code>=300)throw new IOException("HTTP "+code);
                return bytes(c.getInputStream(),obj.optBoolean("book")?20000000:5000000);
            }finally{c.disconnect();}
        }
        throw new IOException("重定向过多");
    }
    static byte[] jsonImage(Object item,int depth){
        if(depth>5)return null;
        if(item instanceof String){
            String text=(String)item;
            if(text.startsWith("data:image/"))text=text.substring(text.indexOf(',')+1);
            try{
                byte[] bytes=android.util.Base64.decode(text,android.util.Base64.DEFAULT);
                BitmapFactory.Options info=new BitmapFactory.Options();info.inJustDecodeBounds=true;
                BitmapFactory.decodeByteArray(bytes,0,bytes.length,info);
                if(info.outWidth>0&&info.outHeight>0)return bytes;
            }catch(IllegalArgumentException ignored){}
        }else if(item instanceof JSONObject){
            for(String key:new String[]{"image","background","wallpaper","base64","data","imageBase64","backgroundImage","images"}){
                byte[] data=jsonImage(((JSONObject)item).opt(key),depth+1);
                if(data!=null)return data;
            }
        }else if(item instanceof JSONArray){
            JSONArray list=(JSONArray)item;
            for(int i=0;i<Math.min(list.length(),32);i++){
                byte[] data=jsonImage(list.opt(i),depth+1);if(data!=null)return data;
            }
        }
        return null;
    }
    static byte[] wallpaperBytes(byte[] data)throws Exception{
        int n=0;
        while(n<data.length && n<128 && ((data[n]&255)<=32 || data[n]==-17 || data[n]==-69 || data[n]==-65))n++;
        if(n>=data.length || (data[n]!='{' && data[n]!='[' && data[n]!='"'))return data;
        try{
            Object json=new JSONTokener(new String(data,n,data.length-n,StandardCharsets.UTF_8)).nextValue();
            byte[] image=jsonImage(json,0);
            if(image!=null)return image;
        }catch(JSONException ignored){}
        throw new IOException("JSON 需包含 Base64 图片或图片数据地址");
    }
    void image(String key,byte[] data)throws Exception{
        BitmapFactory.Options opt=new BitmapFactory.Options();opt.inJustDecodeBounds=true;
        BitmapFactory.decodeByteArray(data,0,data.length,opt);
        if(opt.outWidth<=0||opt.outHeight<=0)throw new IOException(key.startsWith("paper")?"请选择 JPG、PNG 或内含图片的 JSON 文件":"封面文件不是可读取的图片");
        opt.inJustDecodeBounds=false;opt.inSampleSize=1;
        int limit=key.startsWith("paper")?2400:880;
        while(Math.max(opt.outWidth,opt.outHeight)/opt.inSampleSize>limit)opt.inSampleSize*=2;
        Bitmap b=BitmapFactory.decodeByteArray(data,0,data.length,opt);
        if(b==null)throw new IOException(key.startsWith("paper")?"无法读取这张背景图，请选择有效的 JPG 或 PNG":"无法读取这张封面，请选择有效图片");
        ByteArrayOutputStream out=new ByteArrayOutputStream();
        try{
            if(!b.compress(Bitmap.CompressFormat.JPEG,92,out))throw new IOException("图片保存失败");
            save(key,out.toByteArray());
        }finally{b.recycle();}
    }
    void failed(int id,Exception e){
        String message=e.getMessage();
        if(e instanceof javax.net.ssl.SSLException){
            message="HTTPS 握手失败，站点或网络中断了安全连接";
            for(Throwable cause=e;cause!=null;cause=cause.getCause()){
                if(cause instanceof javax.net.ssl.SSLPeerUnverifiedException||cause instanceof java.security.cert.CertificateException||cause instanceof java.security.cert.CertPathValidatorException)
                    message="站点证书不受信任或域名不匹配";
                if(cause instanceof java.security.cert.CertificateExpiredException||cause instanceof java.security.cert.CertificateNotYetValidException){
                    message="证书不在有效期内，请检查系统时间";break;
                }
            }
        }else if(e instanceof SocketTimeoutException)message="网络超时";
        else if(e instanceof UnknownHostException)message="域名无法解析";
        else if(e instanceof ConnectException)message="网站无法连接";
        else if(e instanceof SocketException)message="网络连接中断";
        reply(id,null,message==null||message.isEmpty()?"读取失败":message);
    }
    @Override public void onConfigurationChanged(android.content.res.Configuration config){
        super.onConfigurationChanged(config);
        root.post(this::applyStatusBar);
        if(view!=null)view.evaluateJavascript("if(typeof systemChanged==='function')systemChanged()",null);
    }
    public final class Port {
        @JavascriptInterface public void controls(boolean keys,boolean hide,boolean expand){
            runOnUiThread(()->{
                if(view==null)return;
                pageKeys=keys;
                hideStatus=hide;
                setCutout(!hide||expand);
                applyStatusBar();
            });
        }
        @JavascriptInterface public boolean systemDark(){
            return (getResources().getConfiguration().uiMode & android.content.res.Configuration.UI_MODE_NIGHT_MASK)==android.content.res.Configuration.UI_MODE_NIGHT_YES;
        }
        @JavascriptInterface public int battery(){return ((BatteryManager)getSystemService(BATTERY_SERVICE)).getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY);}
        @JavascriptInterface public String encodeGB(String query)throws Exception{return URLEncoder.encode(query,"GB18030");}
        @JavascriptInterface public void theme(String color,boolean dark){ paintWindow(color,dark,false); }
        @JavascriptInterface public void shelfTheme(String color,boolean dark){ paintWindow(color,dark,true); }
        private void paintWindow(String color,boolean dark,boolean shelf){
            runOnUiThread(()->{
                if(view==null)return;
                try {
                    String requested=color+dark+shelf;
                    if(requested.equals(windowTheme))return;
                    int bg=Color.parseColor(color);
                    int bottom=shelf?(dark?0xff0b1218:0xfff7f9fc):bg;
                    root.setBackgroundColor(bottom);
                    view.setBackgroundColor(bg);
                    getWindow().setBackgroundDrawable(new android.graphics.drawable.ColorDrawable(bg));
                    getWindow().setStatusBarColor(Color.TRANSPARENT);
                    getWindow().setNavigationBarColor(bottom);
                    if(Build.VERSION.SDK_INT>=30){
                        WindowInsetsController bars=getWindow().getInsetsController();
                        int mask=WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS|WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                        if(bars!=null)bars.setSystemBarsAppearance(dark?0:mask,mask);
                    }else{
                        View decor=getWindow().getDecorView();
                        int mask=View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR|View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
                        decor.setSystemUiVisibility((decor.getSystemUiVisibility()&~mask)|(dark?0:mask));
                    }
                    windowTheme=requested;
                }catch(IllegalArgumentException ignored){}
            });
        }
        @JavascriptInterface public void call(int id,String op,String raw){
            if(op.equals("pick")){runOnUiThread(()->choose(id,raw));return;}
            (op.equals("search")?searchNet:op.equals("get")||op.equals("cover")?net:disk).execute(()->{
                try{
                    JSONObject o=new JSONObject(raw);String k=o.optString("key"),r="";
                    switch(op){
                        case "search":case "get":r=decode(fetch(o));break;
                        case "cover":
                            // A failed background thumbnail must never report an import error.
                            try{image(k,fetch(o));r=k;}catch(Exception ignored){r="";}
                            break;
                        case "write":save(k,o.getString("value").getBytes(StandardCharsets.UTF_8));break;
                        case "erase":file(k).delete();break;
                        default:throw new IOException("无效请求");
                    }
                    reply(id,r,null);
                }catch(Exception e){failed(id,e);}
            });
        }
    }
    void choose(int id,String raw){
        try{
            if(pending>=0){reply(id,null,"请先完成上次选择");return;}
            JSONObject options=new JSONObject(raw);
            kind=options.getString("kind");
            pickingJSON=kind.startsWith("paper")&&"json".equals(options.optString("format"));
            pending=id;
            if(kind.endsWith(".jpg")&&"album".equals(options.optString("format"))){
                if(Build.VERSION.SDK_INT>=33){
                    try{
                        startActivityForResult(new Intent(android.provider.MediaStore.ACTION_PICK_IMAGES).setType("image/*"),32);
                        return;
                    }catch(ActivityNotFoundException ignored){}
                }
                try{
                    startActivityForResult(new Intent(Intent.ACTION_PICK).setType("image/*"),32);
                    return;
                }catch(ActivityNotFoundException ignored){}
            }
            Intent i=new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE);
            i.setType(kind.endsWith(".jpg")&&!kind.startsWith("paper")?"image/*":"*/*");
            if(kind.startsWith("paper"))i.putExtra(Intent.EXTRA_MIME_TYPES,pickingJSON
                ?new String[]{"application/json","text/json","text/plain","application/octet-stream"}
                :new String[]{"image/*","application/octet-stream"});
            startActivityForResult(i,32);
        }catch(Exception e){pending=-1;failed(id,e);}
    }
    @Override protected void onActivityResult(int code,int status,Intent intent){
        super.onActivityResult(code,status,intent);
        if(code!=32||pending<0)return;
        int id=pending;String mode=kind;boolean json=pickingJSON;pending=-1;pickingJSON=false;
        if(status!=RESULT_OK||intent==null||intent.getData()==null){reply(id,null,"cancel");return;}
        Uri u=intent.getData();
        disk.execute(()->{
            try{
                boolean font=mode.equals("font");
                byte[] b=bytes(getContentResolver().openInputStream(u),font?100000000:mode.endsWith(".jpg")?40000000:20000000);
                if(mode.endsWith(".jpg")){image(mode,json?wallpaperBytes(b):b);reply(id,mode,null);return;}
                String name="本地书籍";
                try(Cursor c=getContentResolver().query(u,new String[]{OpenableColumns.DISPLAY_NAME},null,null,null)){if(c!=null&&c.moveToFirst())name=c.getString(0);}
                if(font){
                    int header=b.length<12?0:java.nio.ByteBuffer.wrap(b).getInt();
                    if(header!=0x00010000 && header!=0x4f54544f)throw new IOException("请选择可用的 TTF 或 OTF 字体");
                    String key="font"+UUID.nameUUIDFromBytes(b)+(header==0x4f54544f?".otf":".ttf");
                    save(key,b);
                    reply(id,new JSONObject().put("name",name).put("key",key).toString(),null);
                }else reply(id,new JSONObject().put("name",name).put("text",decode(b)).toString(),null);
            }catch(Exception e){failed(id,e);}
        });
    }
}
