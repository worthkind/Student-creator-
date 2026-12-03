package org.worthkind.studentcreators;
import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.concurrent.atomic.AtomicLong;

public final class NativeAccountClientTest {
    private static int checks;
    private static final String USER="11111111-1111-4111-8111-111111111111", OTHER="22222222-2222-4222-8222-222222222222";
    private static final String TOKEN="fixture.access.token", REFRESH="fixture_refresh_1234", NEW_REFRESH="fixture_refresh_5678";
    private static final String COOKIE="__Secure-wk_refresh=";
    private static byte[] bytes(String v){return v.getBytes(StandardCharsets.UTF_8);}
    private static void check(boolean b){if(!b)throw new AssertionError("Native account invariant failed");checks++;}
    interface Task{void run()throws Exception;}
    private static void denied(Task t)throws Exception{try{t.run();}catch(IOException|IllegalArgumentException e){checks++;return;}throw new AssertionError("Expected denial");}
    private static Map<String,List<String>> cookies(String v){return Collections.singletonMap("Set-Cookie",Collections.singletonList(COOKIE+v+"; Max-Age=604800; Path=/api/hosted-auth; HttpOnly; Secure; SameSite=Strict"));}
    private static final class Conn extends HttpURLConnection {
        final int status;final String body;final Map<String,List<String>> headers;boolean closed;String path;Runnable during;String type="application/json; charset=utf-8";ByteArrayOutputStream sent=new ByteArrayOutputStream();
        Conn(int status,String body,Map<String,List<String>> headers)throws Exception{super(new URL("https://fixture.example.invalid"));this.status=status;this.body=body;this.headers=headers;}
        public void connect(){}public boolean usingProxy(){return false;}public void disconnect(){closed=true;}
        public int getResponseCode(){if(during!=null)during.run();return status;}public String getContentType(){return type;}public long getContentLengthLong(){return bytes(body).length;}
        public InputStream getInputStream(){return new ByteArrayInputStream(bytes(body));}public InputStream getErrorStream(){return getInputStream();}
        public OutputStream getOutputStream(){return sent;}public Map<String,List<String>> getHeaderFields(){return headers;}
    }
    private static final class Fixture {
        final AtomicLong clock=new AtomicLong(1000);final ArrayDeque<Conn> queue=new ArrayDeque<>();final NativeAccountClient client;
        Fixture(){NativeAccountTransport t=new NativeAccountTransport("https://fixture.example.invalid",uri->{Conn c; synchronized(queue){c=queue.remove();}c.path=uri.getPath();return c;});client=new NativeAccountClient(t,new NativeAccountClient.Decoder(){
            public NativeAccountClient.SessionEnvelope session(String json){return new NativeAccountClient.SessionEnvelope(TOKEN,json,120);}
            public String accountUser(String json){return json;}
            public boolean confirmed(String json,String prop){return "ok".equals(json);}
        },clock::get);}
        Conn add(int status,String body,Map<String,List<String>> headers)throws Exception{Conn c=new Conn(status,body,headers);queue.add(c);return c;}
        Conn add(int status,String body)throws Exception{return add(status,body,Collections.emptyMap());}
        Conn login()throws Exception{Conn c=add(200,USER,cookies(REFRESH));client.signIn(bytes("{}"));check(client.signedIn());return c;}
    }
    public static void main(String[] args)throws Exception{
        check(REFRESH.equals(NativeAccountTransport.refreshFrom(cookies(REFRESH))));
        for(String v:new String[]{COOKIE+REFRESH+"; Path=/; HttpOnly; Secure; SameSite=Strict",COOKIE+REFRESH+"; Path=/api/hosted-auth; Secure; SameSite=Strict",COOKIE+REFRESH+"; Path=/api/hosted-auth; Secure; HttpOnly; SameSite=Strict; Domain=example.invalid"})denied(()->NativeAccountTransport.refreshFrom(Collections.singletonMap("Set-Cookie",Collections.singletonList(v))));
        denied(()->NativeAccountTransport.refreshFrom(Collections.singletonMap("Set-Cookie",Arrays.asList(cookies(REFRESH).get("Set-Cookie").get(0),cookies(NEW_REFRESH).get("Set-Cookie").get(0)))));
        Fixture f=new Fixture();Conn sign=f.login();check(sign.path.equals("/api/hosted-auth/sign-in"));check(sign.closed);check(!sign.getInstanceFollowRedirects());check("https://fixture.example.invalid".equals(sign.getRequestProperty("Origin")));check(sign.getRequestProperty("Cookie")==null);
        Conn state=f.add(200,USER,cookies("ignored_refresh"));check(USER.equals(f.client.account()));check(state.getRequestProperty("Cookie")==null);check(("Bearer "+TOKEN).equals(state.getRequestProperty("Authorization")));check(state.closed);
        f.clock.set(100000);Conn refresh=f.add(200,USER,cookies(NEW_REFRESH));f.add(200,USER);check(USER.equals(f.client.account()));check((COOKIE+REFRESH).equals(refresh.getRequestProperty("Cookie")));check(refresh.getRequestProperty("Authorization")==null);
        Conn onboarding=f.add(200,"ok");f.client.initializeIdentity();check(onboarding.path.equals("/api/account/onboarding"));check("application/json".equals(onboarding.getRequestProperty("Content-Type")));check(Arrays.equals(onboarding.sent.toByteArray(),bytes("{}")));
        Conn upload=f.add(200,"ok");f.client.uploadIdentity(USER,"application/pdf",bytes("%PDF-test"));check(upload.path.equals("/api/identity/evidence/"+USER));check(upload.getRequestProperty("Cookie")==null);check("application/pdf".equals(upload.getRequestProperty("Content-Type")));check(Arrays.equals(upload.sent.toByteArray(),bytes("%PDF-test")));
        denied(()->f.client.uploadIdentity("../bad","application/pdf",bytes("%PDF-test")));denied(()->f.client.uploadIdentity(USER,"text/plain",bytes("%PDF-test")));
        Conn logout=f.add(503,"not-ok");check(!f.client.logout());check(!f.client.signedIn());check((COOKIE+NEW_REFRESH).equals(logout.getRequestProperty("Cookie")));denied(()->f.client.account());
        Fixture wrong=new Fixture();wrong.login();wrong.add(200,OTHER);denied(()->wrong.client.account());check(!wrong.client.signedIn());
        Fixture revoked=new Fixture();revoked.login();revoked.add(401,"denied");denied(()->revoked.client.account());check(!revoked.client.signedIn());
        Fixture stale=new Fixture();stale.login();Conn slow=stale.add(200,USER);slow.during=stale.client::discard;denied(()->stale.client.account());check(!stale.client.signedIn());
        Fixture foreignRefresh=new Fixture();foreignRefresh.login();foreignRefresh.clock.set(100000);foreignRefresh.add(200,OTHER,cookies(NEW_REFRESH));denied(()->foreignRefresh.client.account());check(!foreignRefresh.client.signedIn());
        Fixture redirect=new Fixture();Conn redirected=redirect.add(302,"",Collections.emptyMap());denied(()->redirect.client.signIn(bytes("{}")));check(redirected.closed);check(!redirect.client.signedIn());
        Fixture invalidCookie=new Fixture();invalidCookie.add(200,USER);denied(()->invalidCookie.client.signIn(bytes("{}")));check(!invalidCookie.client.signedIn());
        denied(()->NativeAccountTransport.readBounded(new ByteArrayInputStream(new byte[]{(byte)0xc0,(byte)0xaf}),8));denied(()->NativeAccountTransport.readBounded(new ByteArrayInputStream(new byte[9]),8));
        for(String origin:new String[]{"http://fixture.example.invalid","https://fixture.example.invalid:444","https://user@fixture.example.invalid","https://fixture.example.invalid/route","https://127.0.0.1","https://localhost","https://host.local"})denied(()->new NativeAccountTransport(origin));
        // A native creator request uses only the fixed existing API and current bearer.
        Fixture posts=new Fixture();posts.login();Conn post=posts.add(200,"ok");
        posts.client.textPosts(bytes("{\"action\":\"own\"}"));
        check(post.path.equals("/api/creator-posts"));check(("Bearer "+TOKEN).equals(post.getRequestProperty("Authorization")));check(post.getRequestProperty("Cookie")==null);
        check(Arrays.equals(post.sent.toByteArray(),bytes("{\"action\":\"own\"}")));
        denied(()->posts.client.textPosts(new byte[32769]));
        Conn postRevoked=posts.add(401,"denied");denied(()->posts.client.textPosts(bytes("{}")));check(postRevoked.closed);check(!posts.client.signedIn());
        Fixture stalePost=new Fixture();stalePost.login();Conn old=stalePost.add(200,"ok");old.during=stalePost.client::discard;denied(()->stalePost.client.textPosts(bytes("{}")));
        // Concurrent expired requests must share one refresh, not reuse a rotating cookie.
        Fixture concurrent=new Fixture();concurrent.login();concurrent.clock.set(100000);
        Conn concurrentRefresh=concurrent.add(200,USER,cookies(NEW_REFRESH));
        Conn account1=concurrent.add(200,USER);Conn account2=concurrent.add(200,USER);
        java.util.concurrent.CountDownLatch inRefresh=new java.util.concurrent.CountDownLatch(1), releaseRefresh=new java.util.concurrent.CountDownLatch(1), secondStarted=new java.util.concurrent.CountDownLatch(1);
        concurrentRefresh.during=()->{inRefresh.countDown();try{if(!releaseRefresh.await(3,java.util.concurrent.TimeUnit.SECONDS))throw new AssertionError("Refresh test timed out");}catch(InterruptedException e){throw new AssertionError(e);}};
        java.util.concurrent.ExecutorService pool=java.util.concurrent.Executors.newFixedThreadPool(2);
        try{
            java.util.concurrent.Future<String> first=pool.submit(concurrent.client::account);
            check(inRefresh.await(3,java.util.concurrent.TimeUnit.SECONDS));
            java.util.concurrent.Future<String> second=pool.submit(()->{secondStarted.countDown();return concurrent.client.account();});
            check(secondStarted.await(3,java.util.concurrent.TimeUnit.SECONDS));
            // Wait for the second task to either contend on the refresh lock or finish incorrectly.
            // Bounded wait: old behavior completes before the first response is released.
            try{second.get(200,java.util.concurrent.TimeUnit.MILLISECONDS);}catch(java.util.concurrent.TimeoutException expected){}catch(java.util.concurrent.ExecutionException ignored){}
            releaseRefresh.countDown();
            check(USER.equals(first.get(3,java.util.concurrent.TimeUnit.SECONDS)));
            check(USER.equals(second.get(3,java.util.concurrent.TimeUnit.SECONDS)));
            check(concurrent.client.signedIn());check(concurrentRefresh.path.equals("/api/hosted-auth/refresh"));
            check(account1.path.equals("/api/account/state")&&account2.path.equals("/api/account/state"));
        }finally{releaseRefresh.countDown();pool.shutdownNow();}
        // Replacement is an authenticated fixed-route operation; it never uploads or verifies identity.
        Fixture replacement=new Fixture();replacement.login();Conn replace=replacement.add(200,"ok");
        java.lang.reflect.Method replacementMethod=NativeAccountClient.class.getMethod("replaceIdentity",String.class);
        replacementMethod.invoke(replacement.client,USER);
        check(replace.path.equals("/api/identity/resubmission"));check(("Bearer "+TOKEN).equals(replace.getRequestProperty("Authorization")));check(replace.getRequestProperty("Cookie")==null);
        check(Arrays.equals(replace.sent.toByteArray(),bytes("{\"action\":\"replace\",\"requestId\":\""+USER+"\"}")));
        denied(()->{try{replacementMethod.invoke(replacement.client,"bad");}catch(java.lang.reflect.InvocationTargetException e){if(e.getCause() instanceof IOException)throw (IOException)e.getCause();throw e;}});
        // Native discovery is the existing provider-confirmed list, not a
        // second catalog, anonymous endpoint or arbitrary room command.
        Fixture broadcasts=new Fixture();broadcasts.login();Conn list=broadcasts.add(200,"[]");
        java.lang.reflect.Method liveMethod=NativeAccountClient.class.getMethod("liveBroadcasts");
        check("[]".equals(liveMethod.invoke(broadcasts.client)));
        check(list.path.equals("/api/broadcasts"));check(("Bearer "+TOKEN).equals(list.getRequestProperty("Authorization")));check(list.getRequestProperty("Cookie")==null);
        check(Arrays.equals(list.sent.toByteArray(),bytes("{\"action\":\"list\"}")));
        Conn staleList=broadcasts.add(200,"[]");staleList.during=broadcasts.client::discard;
        denied(()->{try{liveMethod.invoke(broadcasts.client);}catch(java.lang.reflect.InvocationTargetException e){if(e.getCause() instanceof IOException)throw (IOException)e.getCause();throw e;}});
        check(!broadcasts.client.signedIn());
        Fixture campus=new Fixture();campus.login();Conn listing=campus.add(200,"[]");
        java.lang.reflect.Method browse=NativeAccountClient.class.getMethod("campusBoard",String.class);
        check("[]".equals(browse.invoke(campus.client,"listing")));check(listing.path.equals("/api/campus-board"));
        check(("Bearer "+TOKEN).equals(listing.getRequestProperty("Authorization")));check(listing.getRequestProperty("Cookie")==null);
        check(Arrays.equals(listing.sent.toByteArray(),bytes("{\"action\":\"list\",\"kind\":\"listing\"}")));
        Conn events=campus.add(200,"[]");check("[]".equals(browse.invoke(campus.client,"event")));
        check(Arrays.equals(events.sent.toByteArray(),bytes("{\"action\":\"list\",\"kind\":\"event\"}")));
        denied(()->{try{browse.invoke(campus.client,"checkout");}catch(java.lang.reflect.InvocationTargetException e){if(e.getCause() instanceof IOException)throw (IOException)e.getCause();throw e;}});
        Conn staleCampus=campus.add(200,"[]");staleCampus.during=campus.client::discard;
        denied(()->{try{browse.invoke(campus.client,"listing");}catch(java.lang.reflect.InvocationTargetException e){if(e.getCause() instanceof IOException)throw (IOException)e.getCause();throw e;}});
        check(!campus.client.signedIn());
        Fixture finance=new Fixture();finance.login();Conn purchases=finance.add(200,"{}"),earnings=finance.add(200,"{}");
        java.lang.reflect.Method purchaseMethod=NativeAccountClient.class.getMethod("purchaseHistory"),earningsMethod=NativeAccountClient.class.getMethod("payoutHistory");
        check("{}".equals(purchaseMethod.invoke(finance.client)));check(purchases.path.equals("/api/account/purchases"));check("GET".equals(purchases.getRequestMethod()));check(purchases.sent.size()==0);check(purchases.getRequestProperty("Cookie")==null);check(("Bearer "+TOKEN).equals(purchases.getRequestProperty("Authorization")));
        check("{}".equals(earningsMethod.invoke(finance.client)));check(earnings.path.equals("/api/social/myPayouts"));check("POST".equals(earnings.getRequestMethod()));check(Arrays.equals(earnings.sent.toByteArray(),bytes("{}")));check(earnings.getRequestProperty("Cookie")==null);check(("Bearer "+TOKEN).equals(earnings.getRequestProperty("Authorization")));
        Conn staleFinance=finance.add(200,"{}");staleFinance.during=finance.client::discard;
        denied(()->{try{purchaseMethod.invoke(finance.client);}catch(java.lang.reflect.InvocationTargetException e){if(e.getCause() instanceof IOException)throw (IOException)e.getCause();throw e;}});check(!finance.client.signedIn());
        Fixture revokedFinance=new Fixture();revokedFinance.login();revokedFinance.add(401,"{}");
        denied(()->{try{earningsMethod.invoke(revokedFinance.client);}catch(java.lang.reflect.InvocationTargetException e){if(e.getCause() instanceof IOException)throw (IOException)e.getCause();throw e;}});check(!revokedFinance.client.signedIn());
        Fixture groups=new Fixture();groups.login();Conn groupList=groups.add(200,"[]");
        check("[]".equals(groups.client.studentGroups(USER,bytes("{\"action\":\"mine\"}"))));
        check(groupList.path.equals("/api/student-groups"));check("POST".equals(groupList.getRequestMethod()));
        check(("Bearer "+TOKEN).equals(groupList.getRequestProperty("Authorization")));check(groupList.getRequestProperty("Cookie")==null);
        check(Arrays.equals(groupList.sent.toByteArray(),bytes("{\"action\":\"mine\"}")));
        denied(()->groups.client.studentGroups(OTHER,bytes("{\"action\":\"mine\"}")));check(groups.client.signedIn());
        denied(()->groups.client.studentGroups("not-an-id",bytes("{}")));denied(()->groups.client.studentGroups(USER,new byte[16385]));
        Conn oldGroup=groups.add(200,"[]");oldGroup.during=groups.client::discard;
        denied(()->groups.client.studentGroups(USER,bytes("{\"action\":\"mine\"}")));check(!groups.client.signedIn());
        check(!new Fixture().client.signedIn());
        System.out.println("Native account JVM checks passed: "+checks);
    }
}
