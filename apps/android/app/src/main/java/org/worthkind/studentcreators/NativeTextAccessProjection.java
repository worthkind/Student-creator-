package org.worthkind.studentcreators;

import java.io.IOException;

/** Reject malformed or locked content before it is added to the native UI. */
final class NativeTextAccessProjection {
    static long price(Object value,String visibility)throws IOException{
        if(!(value instanceof Integer||value instanceof Long))throw invalid();
        long price=((Number)value).longValue();
        if(price<0||price>1000000000L||price>0&&(price<20000||"private".equals(visibility)))throw invalid();
        return price;
    }
    static boolean access(boolean discovery,long price,Object value)throws IOException{
        if(!discovery)return true;
        if(!(value instanceof Boolean))throw invalid();
        boolean allowed=(Boolean)value;
        if(price==0&&!allowed)throw invalid();
        return allowed;
    }
    static String body(boolean allowed,boolean present,Object value)throws IOException{
        if(!allowed){if(present)throw invalid();return "";}
        if(!present||!(value instanceof String)||((String)value).length()>4000)throw invalid();
        return (String)value;
    }
    private static IOException invalid(){return new IOException("Invalid text access response");}
}
