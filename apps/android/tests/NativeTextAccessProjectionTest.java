package org.worthkind.studentcreators;

import java.io.IOException;

public final class NativeTextAccessProjectionTest {
    private static int checks;
    private interface Work {void run()throws IOException;}
    private static void check(boolean ok){checks++;if(!ok)throw new AssertionError("assertion "+checks);}
    private static void deny(Work work)throws Exception{try{work.run();throw new AssertionError("expected denial");}catch(IOException expected){checks++;}}
    public static void main(String[] args)throws Exception{
        check(NativeTextAccessProjection.price(0,"private")==0);
        check(NativeTextAccessProjection.price(20000L,"students")==20000);
        for(Object p:new Object[]{"20000",20000.0,19999,-1,1000000001L,null})deny(()->NativeTextAccessProjection.price(p,"public"));
        deny(()->NativeTextAccessProjection.price(20000,"private"));
        check(NativeTextAccessProjection.access(false,20000,null));
        check(!NativeTextAccessProjection.access(true,20000,false));
        check(NativeTextAccessProjection.access(true,20000,true));
        deny(()->NativeTextAccessProjection.access(true,0,false));
        deny(()->NativeTextAccessProjection.access(true,20000,"true"));
        check(NativeTextAccessProjection.body(false,false,null).isEmpty());
        deny(()->NativeTextAccessProjection.body(false,true,"secret"));
        deny(()->NativeTextAccessProjection.body(true,false,null));
        deny(()->NativeTextAccessProjection.body(true,true,42));
        deny(()->NativeTextAccessProjection.body(true,true,"x".repeat(4001)));
        check(NativeTextAccessProjection.body(true,true,"purchased body").equals("purchased body"));
        System.out.println("PASS: "+checks+" native text-access assertions");
    }
}
