package org.worthkind.studentcreators;

import java.io.IOException;
import java.time.Instant;
import java.time.OffsetDateTime;
import java.util.Arrays;

/** A strict display boundary; eligibility is always evaluated by the shared server. */
final class NativeStudentGroupProjection {
    private NativeStudentGroupProjection(){}
    static IOException invalid(){return new IOException("Invalid student group response");}
    static String text(Object value,int min,int max)throws IOException{
        if(!(value instanceof String))throw invalid();String s=(String)value;
        if(s.length()>max||s.trim().length()<min||s.matches("(?s).*[\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F\\x7F].*"))throw invalid();return s;
    }
    static String id(Object v)throws IOException{String s=text(v,36,36);if(!NativeAccountTransport.ID.matcher(s).matches())throw invalid();return s;}
    static String choice(Object v,String...values)throws IOException{String s=text(v,1,32);if(!Arrays.asList(values).contains(s))throw invalid();return s;}
    static String handle(Object v)throws IOException{String s=text(v,0,24);if(!s.isEmpty()&&!s.matches("[a-z][a-z0-9_]{2,23}"))throw invalid();return s;}
    static Instant time(Object v)throws IOException{
        String s=text(v,20,40);if(!s.matches("\\d{4}-\\d\\d-\\d\\dT\\d\\d:\\d\\d:\\d\\d(?:\\.\\d{1,6})?(?:Z|[+-]\\d\\d:\\d\\d)"))throw invalid();
        try{return OffsetDateTime.parse(s).toInstant();}catch(RuntimeException e){throw invalid();}
    }
    static void membership(String view,String visibility,String state,String owner,String actor,String actualCampus,String campus,Object invitation,Object expiry,Instant now)throws IOException{
        if(!actualCampus.equals(campus))throw invalid();
        choice(visibility,"public","private");choice(state,"active","invited","none","left","removed","declined");
        if("invited".equals(state)){id(invitation);if(!time(expiry).isAfter(now)||actor.equals(owner))throw invalid();}
        else if(invitation!=null||expiry!=null)throw invalid();
        if("mine".equals(view)&&!"active".equals(state)||"discover".equals(view)&&(!"public".equals(visibility)||"removed".equals(state))||"invitations".equals(view)&&!"invited".equals(state))throw invalid();
        choice(view,"mine","discover","invitations");
    }
    static void sameGroup(Object value,String expected)throws IOException{if(!id(value).equals(expected))throw invalid();}
    static String parent(Object value,String self)throws IOException{if(value==null)return null;String parent=id(value);if(parent.equals(self))throw invalid();return parent;}
    static void mutation(Object actualGroup,String expectedGroup,Object actualStatus,String expectedStatus)throws IOException{sameGroup(actualGroup,expectedGroup);if(!choice(actualStatus,expectedStatus).equals(expectedStatus))throw invalid();}
}
