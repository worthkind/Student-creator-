package org.worthkind.studentcreators;

import java.io.IOException;
import java.math.BigDecimal;
import java.math.BigInteger;
import java.time.Instant;
import java.time.OffsetDateTime;
import java.util.Arrays;
import java.util.Locale;

/** Strict, display-only financial projection. Never interprets a provider
 * status as a bank confirmation, or a purchase record as a playback grant. */
final class NativeFinanceProjection {
    private NativeFinanceProjection(){}
    static final long MAX_KOBO=9007199254740991L;
    static IOException invalid(){return new IOException("Invalid financial response");}
    static String text(Object value,int max)throws IOException {
        if(!(value instanceof String)||((String)value).isEmpty()||((String)value).length()>max)throw invalid();
        return (String)value;
    }
    static String id(Object value)throws IOException {
        String v=text(value,36);if(!NativeAccountTransport.ID.matcher(v).matches())throw invalid();return v;
    }
    static String choice(Object value,String...allowed)throws IOException {
        String v=text(value,32);if(!Arrays.asList(allowed).contains(v))throw invalid();return v;
    }
    static Instant timestamp(Object value)throws IOException {
        String v=text(value,40);
        if(!v.matches("\\d{4}-\\d\\d-\\d\\dT\\d\\d:\\d\\d:\\d\\d(?:\\.\\d{1,6})?(?:Z|[+-]\\d\\d:\\d\\d)"))throw invalid();
        try{return OffsetDateTime.parse(v).toInstant();}catch(RuntimeException e){throw invalid();}
    }
    static boolean bool(Object value)throws IOException {if(!(value instanceof Boolean))throw invalid();return (Boolean)value;}
    static long integerKobo(Object value,long min)throws IOException {
        if(!(value instanceof Integer||value instanceof Long))throw invalid();long n=((Number)value).longValue();if(n<min||n>MAX_KOBO)throw invalid();return n;
    }
    static BigInteger exactKobo(Object value,boolean signed)throws IOException {
        String v=text(value,32);if(!v.matches(signed?"-?(?:0|[1-9][0-9]{0,29})":"(?:0|[1-9][0-9]{0,29})"))throw invalid();return new BigInteger(v);
    }
    static String money(BigInteger value){return (value.signum()<0?"-":"")+"₦"+String.format(Locale.forLanguageTag("en-NG"),"%,.2f",new BigDecimal(value.abs(),2));}
    static String purchaseLabel(Object environment,Object status,Object recorded)throws IOException {
        String env=choice(environment,"live","test"),state=choice(status,"created","pending","verification_pending","paid","failed","cancelled","expired","disputed","refund_pending","refunded","chargeback");
        boolean access=bool(recorded);if(access&&!"paid".equals(state))throw invalid();
        return ("test".equals(env)?"Test order (no real funds)":"Live order")+" · "+state.replace('_',' ')+"\n"+(access?"Active access record at last check. Viewing permission is checked separately.":"No active access record returned.");
    }
    static String payoutLabel(Object state,Object provider,Object bank)throws IOException {
        String s=choice(state,"pending_review","reserved","rejected","cancelled");
        String p=provider==null?null:choice(provider,"unknown","pending","otp","success","failed","reversed");
        String b=bank==null?null:choice(bank,"unconfirmed","paid","returned");
        String result=s.replace('_',' ');
        if("paid".equals(b))return result+" · Bank payment confirmed";
        if("returned".equals(b))return result+" · Bank return confirmed";
        if(p!=null)return result+" · Provider: "+p+" (bank confirmation pending)";
        return result+" · No bank payment confirmation returned";
    }
    static void validateBalance(BigInteger cleared,BigInteger reserved,BigInteger available)throws IOException {
        if(reserved.signum()<0||available.signum()<0||!cleared.subtract(reserved).max(BigInteger.ZERO).equals(available))throw invalid();
    }
}
