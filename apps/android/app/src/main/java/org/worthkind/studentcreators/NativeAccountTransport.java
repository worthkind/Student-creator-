package org.worthkind.studentcreators;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.CookieHandler;
import java.net.HttpURLConnection;
import java.net.URI;
import java.nio.ByteBuffer;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Map;
import java.util.Locale;
import java.util.regex.Pattern;

/** Fixed-origin transport for the existing invited-account API. No cookie jar,
 * persistence, redirects, arbitrary paths, logs or native payment requests. */
public final class NativeAccountTransport {
    static final int MAX_RESPONSE = 262144;
    static final int MAX_EVIDENCE = 4194304;
    static final String COOKIE = "__Secure-wk_refresh";
    static final Pattern ID = Pattern.compile("[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89aAbB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}");
    static final Pattern JWT = Pattern.compile("[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+");
    static final Pattern REFRESH = Pattern.compile("[A-Za-z0-9_-]{10,512}");
    enum Route { SIGN_IN, REFRESH, LOGOUT, ACCOUNT, ONBOARDING, EVIDENCE, TEXT_POSTS, IDENTITY_REPLACEMENT, BROADCAST_DISCOVERY, CAMPUS_DISCOVERY, STUDENT_GROUPS, PURCHASE_HISTORY, PAYOUT_HISTORY }
    interface ConnectionFactory { HttpURLConnection open(URI destination) throws IOException; }
    static final class Reply {
        final int status; final String body, refresh;
        Reply(int status, String body, String refresh) { this.status=status; this.body=body; this.refresh=refresh; }
    }
    private final URI origin;
    private final String originHeader;
    private final ConnectionFactory connections;
    public NativeAccountTransport(String value) { this(value, uri -> (HttpURLConnection) uri.toURL().openConnection()); }
    NativeAccountTransport(String value, ConnectionFactory connections) {
        origin=URI.create(value);this.connections=java.util.Objects.requireNonNull(connections);
        String host=origin.getHost();
        if (!"https".equals(origin.getScheme()) || host==null || !host.contains(".") || !host.matches("[A-Za-z0-9.-]+")
            || host.matches("[0-9.]+") || host.toLowerCase(Locale.ROOT).endsWith(".local") || origin.getPort()!=-1
            || origin.getRawUserInfo()!=null || !(origin.getRawPath().isEmpty() || "/".equals(origin.getRawPath()))
            || origin.getRawQuery()!=null || origin.getRawFragment()!=null) throw new IllegalArgumentException("Invalid account origin");
        originHeader="https://"+origin.getHost();
    }
    static boolean validBearer(String token) { return token!=null&&token.length()<=8192&&JWT.matcher(token).matches(); }
    static boolean validRefresh(String token) { return token!=null&&REFRESH.matcher(token).matches(); }
    static String refreshFrom(Map<String,List<String>> headers) throws IOException {
        String result=null; boolean found=false;
        for(Map.Entry<String,List<String>> entry:headers.entrySet()){
            if(entry.getKey()==null||!"set-cookie".equalsIgnoreCase(entry.getKey()))continue;
            for(String header:entry.getValue()){
                String[] parts=header.split(";",-1);
                if(!parts[0].trim().startsWith(COOKIE+"="))continue;
                if(found)throw new IOException("Invalid session response");found=true;
                String value=parts[0].trim().substring(COOKIE.length()+1);
                if(value.isEmpty())continue;
                boolean secure=false,httpOnly=false,path=false,strict=false;
                for(int i=1;i<parts.length;i++){
                    String a=parts[i].trim();String lower=a.toLowerCase(Locale.ROOT);
                    if(lower.equals("secure"))secure=true;
                    if(lower.equals("httponly"))httpOnly=true;
                    if(a.equals("Path=/api/hosted-auth"))path=true;
                    if(lower.equals("samesite=strict"))strict=true;
                    if(lower.startsWith("domain=")||lower.startsWith("path=")&&!a.equals("Path=/api/hosted-auth"))throw new IOException("Invalid session response");
                }
                if(!validRefresh(value)||!secure||!httpOnly||!path||!strict)throw new IOException("Invalid session response");result=value;
            }
        }
        return result;
    }
    Reply request(Route route,String bearer,String refresh,byte[] body,String mime,String requestId) throws IOException {
        final String path;final boolean authRoute,post;
        switch(route){
            case SIGN_IN: path="/api/hosted-auth/sign-in";authRoute=true;post=true;break;
            case REFRESH: path="/api/hosted-auth/refresh";authRoute=true;post=true;break;
            case LOGOUT: path="/api/hosted-auth/logout";authRoute=true;post=true;break;
            case PURCHASE_HISTORY: path="/api/account/purchases";authRoute=false;post=false;break;
            case PAYOUT_HISTORY: path="/api/social/myPayouts";authRoute=false;post=true;break;
            case ACCOUNT: path="/api/account/state";authRoute=false;post=false;break;
            case ONBOARDING: path="/api/account/onboarding";authRoute=false;post=true;break;
            case IDENTITY_REPLACEMENT: path="/api/identity/resubmission";authRoute=false;post=true;break;
            case STUDENT_GROUPS: path="/api/student-groups";authRoute=false;post=true;break;
            case CAMPUS_DISCOVERY: path="/api/campus-board";authRoute=false;post=true;break;
            case BROADCAST_DISCOVERY: path="/api/broadcasts";authRoute=false;post=true;break;
            case TEXT_POSTS: path="/api/creator-posts";authRoute=false;post=true;break;
            case EVIDENCE:
                if(requestId==null||!ID.matcher(requestId).matches())throw new IOException("Invalid evidence request");
                path="/api/identity/evidence/"+requestId;authRoute=false;post=true;break;
            default: throw new IOException("Invalid account request");
        }
        if(bearer!=null&&!validBearer(bearer)||refresh!=null&&!validRefresh(refresh)||!authRoute&&refresh!=null||!authRoute&&bearer==null
            ||route==Route.SIGN_IN&&(bearer!=null||refresh!=null)||route==Route.REFRESH&&(bearer!=null||refresh==null))throw new IOException("Invalid account request");
        if(route==Route.SIGN_IN&&(body==null||body.length==0||body.length>4096||!"application/json".equals(mime)))throw new IOException("Invalid sign-in request");
        if(route==Route.EVIDENCE&&(body==null||body.length<8||body.length>MAX_EVIDENCE||!("image/jpeg".equals(mime)||"image/png".equals(mime)||"application/pdf".equals(mime))))throw new IOException("Invalid evidence file");
        if(route==Route.ONBOARDING&&(body==null||!"{}".equals(new String(body,StandardCharsets.UTF_8))||!"application/json".equals(mime)))throw new IOException("Invalid onboarding request");
        if(route==Route.TEXT_POSTS&&(body==null||body.length==0||body.length>32768||!"application/json".equals(mime)))throw new IOException("Invalid text post request");
        if(route==Route.STUDENT_GROUPS&&(body==null||body.length==0||body.length>16384||!"application/json".equals(mime)))throw new IOException("Invalid student group request");
        if(route==Route.CAMPUS_DISCOVERY&&(body==null||(!"{\"action\":\"list\",\"kind\":\"listing\"}".equals(new String(body,StandardCharsets.UTF_8))&&!"{\"action\":\"list\",\"kind\":\"event\"}".equals(new String(body,StandardCharsets.UTF_8)))||!"application/json".equals(mime)))throw new IOException("Invalid campus discovery request");
        if(route==Route.BROADCAST_DISCOVERY&&(body==null||!"{\"action\":\"list\"}".equals(new String(body,StandardCharsets.UTF_8))||!"application/json".equals(mime)))throw new IOException("Invalid broadcast discovery request");
        if(route==Route.IDENTITY_REPLACEMENT&&(body==null||body.length==0||body.length>4096||!"application/json".equals(mime)))throw new IOException("Invalid replacement request");
        if(route==Route.PAYOUT_HISTORY&&(body==null||!"{}".equals(new String(body,StandardCharsets.UTF_8))||!"application/json".equals(mime)))throw new IOException("Invalid payout history request");
        if(route!=Route.STUDENT_GROUPS&&route!=Route.PAYOUT_HISTORY&&route!=Route.CAMPUS_DISCOVERY&&route!=Route.BROADCAST_DISCOVERY&&route!=Route.IDENTITY_REPLACEMENT&&route!=Route.SIGN_IN&&route!=Route.EVIDENCE&&route!=Route.ONBOARDING&&route!=Route.TEXT_POSTS&&(body!=null||mime!=null))throw new IOException("Unexpected request body");
        // The app owns its cookie lifecycle; fail closed if another global jar was installed.
        if(CookieHandler.getDefault()!=null)throw new IOException("Account transport unavailable");
        HttpURLConnection c=connections.open(origin.resolve(path));
        try{
            c.setInstanceFollowRedirects(false);c.setRequestMethod(post?"POST":"GET");c.setConnectTimeout(8000);c.setReadTimeout(8000);c.setUseCaches(false);
            c.setRequestProperty("Accept","application/json");c.setRequestProperty("Cache-Control","no-store");
            if(post)c.setRequestProperty("Origin",originHeader);
            if(bearer!=null)c.setRequestProperty("Authorization","Bearer "+bearer);
            if(refresh!=null)c.setRequestProperty("Cookie",COOKIE+"="+refresh);
            if(body!=null){c.setDoOutput(true);c.setFixedLengthStreamingMode(body.length);c.setRequestProperty("Content-Type",mime);try(OutputStream out=c.getOutputStream()){out.write(body);}}
            else if(post){c.setDoOutput(true);c.setFixedLengthStreamingMode(0);try(OutputStream out=c.getOutputStream()){} }
            int status=c.getResponseCode();
            if(status<200||status>=600||status>=300&&status<400)throw new IOException("Account service unavailable");
            String type=c.getContentType();
            if(type==null||!"application/json".equals(type.split(";",2)[0].trim().toLowerCase(Locale.ROOT))||c.getContentLengthLong()>MAX_RESPONSE)throw new IOException("Account service unavailable");
            String text;InputStream stream=status>=400?c.getErrorStream():c.getInputStream();if(stream==null)throw new IOException("Account service unavailable");
            try(InputStream in=stream){text=readBounded(in,MAX_RESPONSE);}
            return new Reply(status,text,authRoute?refreshFrom(c.getHeaderFields()):null);
        }finally{c.disconnect();}
    }
    static String readBounded(InputStream in,int max) throws IOException {
        ByteArrayOutputStream out=new ByteArrayOutputStream();byte[] buffer=new byte[4096];
        for(int n;(n=in.read(buffer))!=-1;){if(Thread.currentThread().isInterrupted()||n>max-out.size())throw new IOException("Account request interrupted or oversized");out.write(buffer,0,n);}
        return StandardCharsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT).onUnmappableCharacter(CodingErrorAction.REPORT).decode(ByteBuffer.wrap(out.toByteArray())).toString();
    }
}
