package org.worthkind.studentcreators;
import java.time.Instant;
import java.io.IOException;
final class NativeStudentGroupProjectionTest {
    static int checks=0;static final String ACTOR="11111111-1111-4111-8111-111111111111",OWNER="22222222-2222-4222-8222-222222222222",GROUP="33333333-3333-4333-8333-333333333333",CAMPUS="44444444-4444-4444-8444-444444444444",INVITE="55555555-5555-4555-8555-555555555555";
    static final Instant NOW=Instant.parse("2026-12-01T20:00:00Z");static final String FUTURE="2026-12-02T20:00:00+00:00";
    interface Work{void run()throws Exception;}
    static void check(boolean condition){checks++;if(!condition)throw new AssertionError("check "+checks);}
    static void denied(Work work)throws Exception{checks++;try{work.run();throw new AssertionError("unexpected success "+checks);}catch(IOException expected){}}
    static void membership(String view,String visibility,String state,String owner,String school,Object invite,Object expiry)throws Exception{NativeStudentGroupProjection.membership(view,visibility,state,owner,ACTOR,school,CAMPUS,invite,expiry,NOW);}
    public static void main(String[] args)throws Exception{
        membership("mine","private","active",OWNER,CAMPUS,null,null);check(true);
        membership("discover","public","none",OWNER,CAMPUS,null,null);check(true);
        membership("invitations","private","invited",OWNER,CAMPUS,INVITE,FUTURE);check(true);
        denied(()->membership("discover","private","active",OWNER,CAMPUS,null,null));
        denied(()->membership("mine","private","invited",OWNER,CAMPUS,INVITE,FUTURE));
        denied(()->membership("discover","public","removed",OWNER,CAMPUS,null,null));
        denied(()->membership("invitations","private","invited",ACTOR,CAMPUS,INVITE,FUTURE));
        denied(()->membership("invitations","private","invited",OWNER,OWNER,INVITE,FUTURE));
        denied(()->membership("invitations","private","invited",OWNER,CAMPUS,INVITE,NOW.toString()));
        denied(()->membership("invitations","private","invited",OWNER,CAMPUS,new String[]{INVITE},FUTURE));
        denied(()->membership("mine","private","active",OWNER,CAMPUS,INVITE,FUTURE));
        denied(()->membership("mine","private","active",OWNER,CAMPUS,null,FUTURE));
        denied(()->membership("invitations","private","active",OWNER,CAMPUS,null,null));
        check(NativeStudentGroupProjection.time(FUTURE).equals(Instant.parse("2026-12-02T20:00:00Z")));
        denied(()->NativeStudentGroupProjection.time("2026-12-02"));denied(()->NativeStudentGroupProjection.time(new String[]{FUTURE}));
        check(NativeStudentGroupProjection.parent(null,GROUP)==null);check(NativeStudentGroupProjection.parent(OWNER,GROUP).equals(OWNER));denied(()->NativeStudentGroupProjection.parent(GROUP,GROUP));
        NativeStudentGroupProjection.mutation(GROUP,GROUP,"removed","removed");check(true);
        denied(()->NativeStudentGroupProjection.mutation(OWNER,GROUP,"removed","removed"));denied(()->NativeStudentGroupProjection.mutation(GROUP,GROUP,"active","removed"));
        denied(()->NativeStudentGroupProjection.id(new String[]{GROUP}));denied(()->NativeStudentGroupProjection.text("a\u0000b",3,100));denied(()->NativeStudentGroupProjection.text("x".repeat(101),3,100));check("hello\nworld".equals(NativeStudentGroupProjection.text("hello\nworld",3,100)));
        check(NativeStudentGroupProjection.handle("student_1").equals("student_1"));denied(()->NativeStudentGroupProjection.handle("@student_1"));
        System.out.println("Native student-group projection checks passed: "+checks);
    }
}
