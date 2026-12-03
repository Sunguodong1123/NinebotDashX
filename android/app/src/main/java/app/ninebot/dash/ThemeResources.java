package app.ninebot.dash;

import android.content.Context;
import android.graphics.BitmapFactory;
import android.graphics.Movie;
import android.util.AtomicFile;
import org.json.JSONObject;
import java.io.*;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.*;

/** Data-only styles shared by the preview and streaming renderers. */
final class ThemeResources {
    private static final String ROOT = "https://raw.githubusercontent.com/huajiaoshu520/NinebotDashX/main/theme-resources/v1/";
    private static final int MAX_INDEX = 128 * 1024, MAX_GIF = 4 * 1024 * 1024;
    private static final Object WRITER = new Object();
    private static volatile ThemeResources active;

    final int revision;
    final Map<String,Style> themes = new HashMap<>();
    static final Style DEFAULT = new Style();
    static final class Slot {
        final int dx,dy;
        final Integer color;
        Slot(JSONObject v) throws Exception {
            dx = integer(v,"dx",0,-848,848);
            dy = integer(v,"dy",0,-480,480);
            if (!v.has("color")) { color = null; return; }
            String hex = v.getString("color");
            if (!hex.matches("[a-fA-F0-9]{6}")) throw new IOException("Bad slot color");
            color = 0xff000000 | Integer.parseInt(hex,16);
        }
    }
    static final class Style {
        final Map<String,Slot> slots = new HashMap<>();
        Integer needleGlow;
        File gif;
        Slot slot(float x,float y) {
            return slots.isEmpty() ? null : slots.get(Math.round(x)+","+Math.round(y));
        }
    }
    private static int integer(JSONObject obj,String k,int fallback,int low,int high) throws Exception {
        if (!obj.has(k)) return fallback;
        Object value = obj.get(k);
        if (!(value instanceof Number)) throw new IOException("Invalid "+k);
        double n = ((Number)value).doubleValue();
        if (!Double.isFinite(n) || n != Math.rint(n) || n < low || n > high) throw new IOException("Invalid "+k);
        return (int)n;
    }
    private ThemeResources(int revision) { this.revision = revision; }
    private static File directory(Context c) { return new File(c.getFilesDir(),"dashboard-resources-v1"); }

    private static ThemeResources parse(byte[] data,File dir) throws Exception {
        JSONObject json = new JSONObject(new String(data,StandardCharsets.UTF_8));
        int revision = integer(json,"revision",0,1,Integer.MAX_VALUE);
        if (revision == 0 || integer(json,"schema",0,1,1) != 1) throw new IOException("Unknown theme manifest");
        ThemeResources pack = new ThemeResources(revision);
        JSONObject themes = json.getJSONObject("themes");
        for (Iterator<String> it=themes.keys(); it.hasNext();) {
            String id=it.next();
            if (!Arrays.asList(Dashboard.IDS).contains(id)) throw new IOException("Unknown theme");
            JSONObject obj=themes.getJSONObject(id);
            Style style=new Style();
            if (obj.has("needleGlow")) style.needleGlow=integer(obj,"needleGlow",8,0,24);
            if (obj.has("wallpaperGIF")) {
                String hash=obj.getString("wallpaperGIF");
                if (!hash.matches("[a-f0-9]{64}")) throw new IOException("Invalid image hash");
                style.gif=new File(dir,hash+".gif");
            }
            if (obj.has("slots")) {
                JSONObject slots=obj.getJSONObject("slots");
                if (slots.length()>256) throw new IOException("Too many labels");
                for (Iterator<String> keys=slots.keys(); keys.hasNext();) {
                    String key=keys.next(); String[] p=key.split(",",-1);
                    if(p.length!=2)throw new IOException("Invalid label position");
                    int x=Integer.parseInt(p[0]), y=Integer.parseInt(p[1]);
                    if(x < -848 || x > 848 || y < -480 || y > 480 || !key.equals(x+","+y))throw new IOException("Invalid label position");
                    style.slots.put(key,new Slot(slots.getJSONObject(key)));
                }
            }
            pack.themes.put(id,style);
        }
        return pack;
    }

    static ThemeResources current(Context context) {
        if(active!=null)return active;
        synchronized(WRITER) {
            if(active!=null)return active;
            File dir=directory(context);
            try {
                ThemeResources cached=parse(new AtomicFile(new File(dir,"index.json")).readFully(),dir);
                cached.images(false);active=cached;
            } catch(Exception e) { active=new ThemeResources(0); }
            return active;
        }
    }
    static boolean update(Context context) throws Exception {
        current(context);
        synchronized(WRITER) {
            File dir=directory(context);
            byte[] data=download(ROOT+"index.json",MAX_INDEX);
            ThemeResources pack=parse(data,dir);
            if(pack.revision<=active.revision)return false;
            if(!dir.isDirectory()&&!dir.mkdirs())throw new IOException("Cannot save theme pack");
            pack.images(true);
            write(new File(dir,"index.json"),data);
            active=pack;
            return true;
        }
    }
    private void images(boolean fetch) throws Exception {
        HashSet<File> checked=new HashSet<>();
        for(Style style:themes.values()) {
            File file=style.gif;
            if(file==null || !checked.add(file))continue;
            if(file.exists() && file.length()<=MAX_GIF) {
                byte[] saved=new AtomicFile(file).readFully();
                if(valid(file,saved))continue;
            }
            if(!fetch)throw new IOException("Missing wallpaper");
            byte[] blob=download(ROOT+file.getName(),MAX_GIF);
            if(!valid(file,blob))throw new IOException("Invalid wallpaper");
            write(file,blob);
        }
    }
    private static boolean valid(File file,byte[] data) throws Exception {
        StringBuilder hex=new StringBuilder();
        for(byte b:MessageDigest.getInstance("SHA-256").digest(data))hex.append(String.format(Locale.ROOT,"%02x",b&255));
        if(!file.getName().equals(hex+".gif"))return false;
        BitmapFactory.Options opts=new BitmapFactory.Options();opts.inJustDecodeBounds=true;
        BitmapFactory.decodeByteArray(data,0,data.length,opts);
        if(!"image/gif".equals(opts.outMimeType)||opts.outWidth<1||opts.outWidth>1600||opts.outHeight<1||opts.outHeight>1200)return false;
        if(!boundedAnimation(data,opts.outWidth,opts.outHeight))return false;
        Movie movie=Movie.decodeByteArray(data,0,data.length);
        return movie!=null && movie.duration()>0;
    }
    // Count real GIF image descriptors, skipping color tables and LZW sub-blocks.
    private static boolean boundedAnimation(byte[] b,int w,int h) {
        if(b.length<13)return false;
        int table=b[10]&255, i=13, frames=0;
        if((table&128)!=0)i+=3*(2<<(table&7));
        while(i<b.length){
            int marker=b[i++]&255;
            if(marker==0x3b)return frames>=2;
            if(marker==0x21){if(i>=b.length)return false;i++;}
            else if(marker==0x2c){
                if(i+9>b.length)return false;
                int width=(b[i+4]&255)|((b[i+5]&255)<<8),height=(b[i+6]&255)|((b[i+7]&255)<<8);
                if(width<1||height<1||width>w||height>h)return false;
                int flags=b[i+8]&255;i+=9;
                if((flags&128)!=0)i+=3*(2<<(flags&7));
                if(i>=b.length)return false;
                i++; // LZW minimum code size
                if(++frames>120 || (long)frames*w*h>48000000L)return false;
            }else return false;
            int n;
            do{if(i>=b.length)return false;n=b[i++]&255;i+=n;}while(n!=0);
        }
        return false;
    }
    private static void write(File path,byte[] bytes) throws IOException {
        AtomicFile file=new AtomicFile(path);
        FileOutputStream out=file.startWrite();
        try {out.write(bytes);file.finishWrite(out);}
        catch(IOException e){file.failWrite(out);throw e;}
    }
    static byte[] download(String path,int limit) throws IOException {
        HttpURLConnection conn=(HttpURLConnection)new URL(path).openConnection();
        try {
            conn.setConnectTimeout(10000);conn.setReadTimeout(15000);conn.setUseCaches(false);
            int status = conn.getResponseCode();
            if (status == HttpURLConnection.HTTP_NOT_FOUND) throw new FileNotFoundException(path);
            if (status != HttpURLConnection.HTTP_OK || conn.getContentLengthLong() > limit) {
                throw new IOException("Download unavailable");
            }
            try(InputStream in=conn.getInputStream();ByteArrayOutputStream out=new ByteArrayOutputStream()) {
                byte[] buf=new byte[8192];
                for(int n;(n=in.read(buf))!=-1;){if(out.size()+n>limit)throw new IOException("File too large");out.write(buf,0,n);}
                return out.toByteArray();
            }
        } finally {conn.disconnect();}
    }
}
