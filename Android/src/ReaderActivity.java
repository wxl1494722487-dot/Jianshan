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
        root.setOnApplyWindowInsetsListener((v,in)->{
            if(Build.VERSION.SDK_INT>=35){
                android.graphics.Insets padding=in.getInsets(WindowInsets.Type.systemBars()|WindowInsets.Type.displayCutout()|WindowInsets.Type.ime());
                v.setPadding(padding.left,padding.top,padding.right,padding.bottom);
                return WindowInsets.CONSUMED;
            }
            return in;
        });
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
            public void onPageFinished(WebView v,String url){live=true;event("window.life&&life(true)");}
        });
        view.addJavascriptInterface(new Port(),"ReaderHost");
        view.loadUrl("https://"+HOST+"/index.html");
    }
    WebResourceResponse local(String mime,InputStream s){
        return new WebResourceResponse(mime,mime.startsWith("text/")||mime.contains("javascript")||mime.contains("json")?"utf-8":null,200,"OK",Collections.singletonMap("Cache-Control","no-store"),s);
    }
    boolean pageKeys=false;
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
    @Override protected void onResume(){super.onResume();event("window.life&&life(true)");}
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
        opt.inJustDecodeBounds=false;opt.inSampleSize=1;
        int limit=key.startsWith("paper")?2400:880;
        while(Math.max(opt.outWidth,opt.outHeight)/opt.inSampleSize>limit)opt.inSampleSize*=2;
        Bitmap b=BitmapFactory.decodeByteArray(data,0,data.length,opt);
        if(b==null)throw new IOException("图片无法解码");
        ByteArrayOutputStream out=new ByteArrayOutputStream();
        b.compress(Bitmap.CompressFormat.JPEG,92,out);b.recycle();save(key,out.toByteArray());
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
        if(view!=null)view.evaluateJavascript("if(typeof systemChanged==='function')systemChanged()",null);
    }
    public final class Port {
        @JavascriptInterface public void controls(boolean keys,boolean hide){
            runOnUiThread(()->{
                if(view==null)return;
                pageKeys=keys;
                if(Build.VERSION.SDK_INT>=30){
                    WindowInsetsController bars=getWindow().getInsetsController();
                    if(bars==null)return;
                    if(hide)bars.hide(WindowInsets.Type.statusBars());else bars.show(WindowInsets.Type.statusBars());
                } else {
                    if(hide)getWindow().addFlags(WindowManager.LayoutParams.FLAG_FULLSCREEN);
                    else getWindow().clearFlags(WindowManager.LayoutParams.FLAG_FULLSCREEN);
                }
            });
        }
        @JavascriptInterface public boolean systemDark(){
            return (getResources().getConfiguration().uiMode & android.content.res.Configuration.UI_MODE_NIGHT_MASK)==android.content.res.Configuration.UI_MODE_NIGHT_YES;
        }
        @JavascriptInterface public int battery(){return ((BatteryManager)getSystemService(BATTERY_SERVICE)).getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY);}
        @JavascriptInterface public String encodeGB(String query)throws Exception{return URLEncoder.encode(query,"GB18030");}
        @JavascriptInterface public void theme(String color,boolean dark){
            runOnUiThread(()->{
                if(view==null)return;
                try {
                    int bg=Color.parseColor(color);
                    root.setBackgroundColor(bg);view.setBackgroundColor(bg);getWindow().setStatusBarColor(bg);getWindow().setNavigationBarColor(bg);
                    getWindow().getDecorView().setSystemUiVisibility(dark?0:View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR|View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);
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
                        case "cover":image(k,fetch(o));break;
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
            kind=new JSONObject(raw).getString("kind");pending=id;
            Intent i=new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE);
            i.setType(kind.endsWith(".jpg")&&!kind.startsWith("paper")?"image/*":"*/*");startActivityForResult(i,32);
        }catch(Exception e){pending=-1;failed(id,e);}
    }
    @Override protected void onActivityResult(int code,int status,Intent intent){
        super.onActivityResult(code,status,intent);
        if(code!=32||pending<0)return;
        int id=pending;String mode=kind;pending=-1;
        if(status!=RESULT_OK||intent==null||intent.getData()==null){reply(id,null,"cancel");return;}
        Uri u=intent.getData();
        disk.execute(()->{
            try{
                boolean font=mode.equals("font");
                byte[] b=bytes(getContentResolver().openInputStream(u),font?100000000:mode.endsWith(".jpg")?40000000:20000000);
                if(mode.endsWith(".jpg")){image(mode,mode.startsWith("paper")?wallpaperBytes(b):b);reply(id,mode,null);return;}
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
