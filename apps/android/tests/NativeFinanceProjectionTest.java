package org.worthkind.studentcreators;
import java.math.BigInteger;
import java.io.IOException;
import java.time.Instant;
public final class NativeFinanceProjectionTest {
    private static int checks;
    interface Task{void run()throws Exception;}
    static void check(boolean v){if(!v)throw new AssertionError("Financial projection invariant");checks++;}
    static void denied(Task t)throws Exception{try{t.run();}catch(IOException e){checks++;return;}throw new AssertionError("Expected malformed financial projection denial");}
    public static void main(String[] args)throws Exception {
        check(NativeFinanceProjection.money(new BigInteger("123456789012345678901234567890")).equals("₦1,234,567,890,123,456,789,012,345,678.90"));
        check(NativeFinanceProjection.money(new BigInteger("-123")).equals("-₦1.23"));
        check(NativeFinanceProjection.money(BigInteger.ZERO).equals("₦0.00"));
        check(NativeFinanceProjection.integerKobo(20000,20000)==20000);
        denied(()->NativeFinanceProjection.integerKobo("20000",20000));denied(()->NativeFinanceProjection.integerKobo(19999,20000));denied(()->NativeFinanceProjection.integerKobo(9007199254740992L,1));denied(()->NativeFinanceProjection.integerKobo(20000.0,1));
        check(NativeFinanceProjection.timestamp("2026-11-25T11:00:00+01:00").equals(Instant.parse("2026-11-25T10:00:00Z")));denied(()->NativeFinanceProjection.timestamp("2026-11-25"));denied(()->NativeFinanceProjection.timestamp("2026-02-30T00:00:00Z"));
        denied(()->NativeFinanceProjection.id("bad"));denied(()->NativeFinanceProjection.bool("true"));denied(()->NativeFinanceProjection.exactKobo("-1",false));denied(()->NativeFinanceProjection.exactKobo("1e3",true));denied(()->NativeFinanceProjection.exactKobo(123,true));
        check(NativeFinanceProjection.purchaseLabel("test","paid",true).contains("no real funds"));check(NativeFinanceProjection.purchaseLabel("live","paid",true).contains("Viewing permission is checked separately"));denied(()->NativeFinanceProjection.purchaseLabel("live","refunded",true));denied(()->NativeFinanceProjection.purchaseLabel("live","success",false));
        check(NativeFinanceProjection.payoutLabel("reserved","success","unconfirmed").contains("bank confirmation pending"));check(NativeFinanceProjection.payoutLabel("reserved","success","paid").contains("Bank payment confirmed"));check(NativeFinanceProjection.payoutLabel("reserved","reversed","returned").contains("Bank return confirmed"));denied(()->NativeFinanceProjection.payoutLabel("reserved","success","unknown"));
        NativeFinanceProjection.validateBalance(new BigInteger("100"),new BigInteger("30"),new BigInteger("70"));checks++;NativeFinanceProjection.validateBalance(new BigInteger("-100"),new BigInteger("30"),BigInteger.ZERO);checks++;denied(()->NativeFinanceProjection.validateBalance(new BigInteger("100"),new BigInteger("30"),new BigInteger("100")));
        System.out.println("Native finance projection JVM checks passed: "+checks);
    }
}
