package org.worthkind.studentcreators;

import java.io.IOException;
import java.util.Objects;
import java.util.function.LongSupplier;

/** Memory-only account session. The existing server owns eligibility, invitation,
 * request ownership and scanning. This class never exposes a token to UI state. */
public final class NativeAccountClient {
    interface Decoder {
        SessionEnvelope session(String json) throws IOException;
        String accountUser(String json) throws IOException;
        boolean confirmed(String json,String property) throws IOException;
    }
    static final class SessionEnvelope {
        final String bearer,user;final long seconds;
        SessionEnvelope(String bearer,String user,long seconds){this.bearer=bearer;this.user=user;this.seconds=seconds;}
    }
    static final class Denied extends IOException {
        final int status;
        Denied(int status){super("Account request unavailable");this.status=status;}
    }
    private final NativeAccountTransport transport;private final Decoder decoder;private final LongSupplier clock;
    private String bearer,refresh,user;private long expires,generation;
    private final Object refreshLock=new Object();
    NativeAccountClient(NativeAccountTransport transport,Decoder decoder,LongSupplier clock){this.transport=Objects.requireNonNull(transport);this.decoder=Objects.requireNonNull(decoder);this.clock=Objects.requireNonNull(clock);}
    public synchronized void discard(){generation++;bearer=null;refresh=null;user=null;expires=0;}
    public synchronized boolean signedIn(){return user!=null&&refresh!=null;}
    private synchronized long begin(){discard();return generation;}
    private void accept(NativeAccountTransport.Reply reply,long attempt,String expected) throws IOException {
        if(reply.status!=200)throw new Denied(reply.status);
        SessionEnvelope data=decoder.session(reply.body);
        if(data==null||!NativeAccountTransport.validBearer(data.bearer)||data.user==null||!NativeAccountTransport.ID.matcher(data.user).matches()||data.seconds<1||data.seconds>86400||!NativeAccountTransport.validRefresh(reply.refresh)||expected!=null&&!expected.equals(data.user))throw new Denied(401);
        synchronized(this){if(generation!=attempt)throw new Denied(401);bearer=data.bearer;refresh=reply.refresh;user=data.user;expires=clock.getAsLong()+data.seconds*1000;}
    }
    public void signIn(byte[] json) throws IOException {
        long attempt=begin();try{accept(transport.request(NativeAccountTransport.Route.SIGN_IN,null,null,json,"application/json",null),attempt,null);}catch(IOException|RuntimeException e){synchronized(this){if(generation==attempt)discard();}throw new IOException("Sign-in could not be confirmed");}
    }
    private static final class Snapshot{final String bearer,user;final long generation;Snapshot(String bearer,String user,long generation){this.bearer=bearer;this.user=user;this.generation=generation;}}
    private Snapshot current() throws IOException {
        final long attempt;
        synchronized(this){if(!signedIn())throw new Denied(401);if(expires>clock.getAsLong()+30000)return new Snapshot(bearer,user,generation);attempt=generation;}
        // A rotating refresh cookie is single-use. Serialize only refreshes,
        // never hold the account monitor across network I/O or block discard().
        synchronized(refreshLock){
            final String cookie,expected;
            synchronized(this){
                if(generation!=attempt||!signedIn())throw new Denied(401);
                if(expires>clock.getAsLong()+30000)return new Snapshot(bearer,user,generation);
                cookie=refresh;expected=user;
            }
            try{accept(transport.request(NativeAccountTransport.Route.REFRESH,null,cookie,null,null,null),attempt,expected);}catch(IOException|RuntimeException e){synchronized(this){if(generation==attempt)discard();}throw new Denied(401);}
            synchronized(this){if(generation!=attempt||expires<=clock.getAsLong())throw new Denied(401);return new Snapshot(bearer,user,generation);}
        }
    }
    private String privateRequest(NativeAccountTransport.Route route,byte[] body,String mime,String id) throws IOException {
        return privateRequest(route,body,mime,id,null);
    }
    private String privateRequest(NativeAccountTransport.Route route,byte[] body,String mime,String id,String expectedActor) throws IOException {
        Snapshot s=current();if(expectedActor!=null&&!s.user.equals(expectedActor))throw new Denied(409);
        NativeAccountTransport.Reply reply=transport.request(route,s.bearer,null,body,mime,id);
        synchronized(this){
            if(generation!=s.generation||!s.user.equals(user)||expires<=clock.getAsLong())throw new Denied(401);
            if(reply.status==401){if(s.bearer.equals(bearer))discard();throw new Denied(401);}
            if(reply.status<200||reply.status>=300)throw new Denied(reply.status);
            if(route==NativeAccountTransport.Route.ACCOUNT&&!s.user.equals(decoder.accountUser(reply.body))){discard();throw new Denied(401);}
            return reply.body;
        }
    }
    /** Financial records only. No checkout, payout request or provider credentials. */
    public String purchaseHistory() throws IOException {return privateRequest(NativeAccountTransport.Route.PURCHASE_HISTORY,null,null,null);}
    public String payoutHistory() throws IOException {return privateRequest(NativeAccountTransport.Route.PAYOUT_HISTORY,"{}".getBytes(java.nio.charset.StandardCharsets.UTF_8),"application/json",null);}
    public String account() throws IOException {return privateRequest(NativeAccountTransport.Route.ACCOUNT,null,null,null);}
    /** The server validates each command and its actor. No arbitrary endpoint or user ID. */
    public String textPosts(byte[] command) throws IOException {return privateRequest(NativeAccountTransport.Route.TEXT_POSTS,command,"application/json",null);}
    /** Provider-confirmed discovery only. No native media SDK or join token is assumed. */
    public String liveBroadcasts() throws IOException {
        return privateRequest(NativeAccountTransport.Route.BROADCAST_DISCOVERY,"{\"action\":\"list\"}".getBytes(java.nio.charset.StandardCharsets.UTF_8),"application/json",null);
    }
    /** Same group API as the web, bound to the initiating native account. */
    public String studentGroups(String expectedActor,byte[] command) throws IOException {
        if(expectedActor==null||!NativeAccountTransport.ID.matcher(expectedActor).matches())throw new IOException("Invalid group actor");
        return privateRequest(NativeAccountTransport.Route.STUDENT_GROUPS,command,"application/json",null,expectedActor);
    }
    /** Read-only campus board: no native checkout, contact or creation implied. */
    public String campusBoard(String kind) throws IOException {
        if(!"listing".equals(kind)&&!"event".equals(kind))throw new IOException("Invalid campus board kind");
        byte[] body=("{\"action\":\"list\",\"kind\":\""+kind+"\"}").getBytes(java.nio.charset.StandardCharsets.UTF_8);
        return privateRequest(NativeAccountTransport.Route.CAMPUS_DISCOVERY,body,"application/json",null);
    }
    /** Starts a successor request through the existing owner-only server policy. */
    public String replaceIdentity(String requestId) throws IOException {
        if(requestId==null||!NativeAccountTransport.ID.matcher(requestId).matches())throw new IOException("Invalid replacement request");
        byte[] body=("{\"action\":\"replace\",\"requestId\":\""+requestId+"\"}").getBytes(java.nio.charset.StandardCharsets.UTF_8);
        return privateRequest(NativeAccountTransport.Route.IDENTITY_REPLACEMENT,body,"application/json",null);
    }
    public void initializeIdentity() throws IOException {privateRequest(NativeAccountTransport.Route.ONBOARDING,"{}".getBytes(java.nio.charset.StandardCharsets.UTF_8),"application/json",null);}
    public void uploadIdentity(String requestId,String mime,byte[] bytes) throws IOException {
        String json=privateRequest(NativeAccountTransport.Route.EVIDENCE,bytes,mime,requestId);
        if(!decoder.confirmed(json,"received"))throw new IOException("Evidence submission unconfirmed");
    }
    /** Local credentials are always discarded even if the remote response is uncertain. */
    public boolean logout(){
        final String b,r; synchronized(this){b=expires>clock.getAsLong()?bearer:null;r=refresh;discard();}
        if(b==null&&r==null)return true;
        try{NativeAccountTransport.Reply reply=transport.request(NativeAccountTransport.Route.LOGOUT,b,r,null,null,null);return reply.status==200&&decoder.confirmed(reply.body,"signedOut")&&decoder.confirmed(reply.body,"remoteRevoked");}catch(Exception e){return false;}
    }
}
