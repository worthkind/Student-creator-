package org.worthkind.studentcreators;

import android.app.Activity;
import android.app.AlertDialog;
import android.text.InputFilter;
import android.view.View;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;
import org.json.JSONArray;
import org.json.JSONObject;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.Arrays;
import java.util.HashSet;
import java.util.UUID;
import java.util.function.Supplier;

/** Native membership and discussion controls using the canonical server API.
 * No persisted membership, group contents, credentials or payment actions. */
final class NativeStudentGroupsPanel extends LinearLayout {
    private final Activity activity;
    private final Supplier<NativeAccountClient> account;
    private final NativeTextPostPanel.Runner runner;
    private final LinearLayout content,nav;
    private final TextView notice;
    private final Button retry;
    private String actor,campus,view="mine";
    private boolean busy;
    private Group selected;
    private Pending pending;
    private final Runnable expire;
    private static final class Group {
        final String id,owner,title,description,visibility,state,invite;
        final Instant expiry;
        Group(JSONObject r,String view,String actor,String campus)throws Exception{
            id=NativeStudentGroupProjection.id(r.get("id"));owner=NativeStudentGroupProjection.id(r.get("ownerId"));title=NativeStudentGroupProjection.text(r.get("title"),3,100);description=NativeStudentGroupProjection.text(r.get("description"),3,500);
            visibility=NativeStudentGroupProjection.choice(r.get("visibility"),"public","private");state=NativeStudentGroupProjection.choice(r.get("membership"),"active","invited","none","left","removed","declined");
            NativeStudentGroupProjection.time(r.get("createdAt"));Object inv=nullable(r,"invitationId"),until=nullable(r,"inviteUntil");
            NativeStudentGroupProjection.membership(view,visibility,state,owner,actor,NativeStudentGroupProjection.id(r.get("campusId")),campus,inv,until,Instant.now());
            invite=inv==null?null:NativeStudentGroupProjection.id(inv);expiry=until==null?null:NativeStudentGroupProjection.time(until);
        }
    }
    private static final class Pending {
        final byte[] bytes;final String group,status,target;final String action;
        Pending(JSONObject command,String action,String group,String status,String target){this.bytes=command.toString().getBytes(StandardCharsets.UTF_8);this.action=action;this.group=group;this.status=status;this.target=target;}
        void erase(){Arrays.fill(bytes,(byte)0);}
    }
    NativeStudentGroupsPanel(Activity activity,Supplier<NativeAccountClient> account,NativeTextPostPanel.Runner runner){
        super(activity);this.activity=activity;this.account=account;this.runner=runner;setOrientation(VERTICAL);setSaveEnabled(false);
        TextView heading=new TextView(activity);heading.setText("Student groups");heading.setTextSize(20);addView(heading);
        notice=new TextView(activity);notice.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);addView(notice);
        nav=new LinearLayout(activity);nav.setOrientation(VERTICAL);addView(nav);
        button(nav,"My student groups",v->list("mine",null,null));button(nav,"Discover public groups",v->list("discover",null,null));button(nav,"Group invitations",v->list("invitations",null,null));
        button(nav,"Create student group",v->createForm());retry=button(this,"Retry exact unconfirmed group request",v->send());
        content=new LinearLayout(activity);content.setOrientation(VERTICAL);addView(content);
        expire=()->{selected=null;content.removeAllViews();notice.setText("Private group data expired. Refresh memberships to continue.");};setVisibility(GONE);update(false);
    }
    private Button button(LinearLayout parent,String label,OnClickListener click){Button b=new Button(activity);b.setText(label);b.setSaveEnabled(false);b.setOnClickListener(click);parent.addView(b);return b;}
    private void label(LinearLayout parent,String text){TextView t=new TextView(activity);t.setText(text);t.setTextIsSelectable(false);t.setSaveEnabled(false);parent.addView(t);}
    private EditText field(LinearLayout parent,String title,int max,boolean single){EditText e=new EditText(activity);e.setHint(title);e.setContentDescription(title);e.setSingleLine(single);e.setFilters(new InputFilter[]{new InputFilter.LengthFilter(max)});e.setSaveEnabled(false);e.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO);parent.addView(e);return e;}
    private LinearLayout section(LinearLayout parent){LinearLayout l=new LinearLayout(activity);l.setOrientation(VERTICAL);l.setSaveEnabled(false);parent.addView(l);return l;}
    void showFor(String user,String school,boolean eligible){
        if(actor!=null&&(!actor.equals(user)||!java.util.Objects.equals(campus,school)))reset();
        actor=user;campus=school;
        if(!eligible||school==null){reset();return;}setVisibility(VISIBLE);notice.setText(pending==null?"Verified student groups at your institution.":"An earlier request is unconfirmed. Refresh or retry its exact contents.");update(busy);
    }
    void hide(){removeCallbacks(expire);selected=null;content.removeAllViews();notice.setText("");setVisibility(GONE);}
    void reset(){if(pending!=null)pending.erase();pending=null;actor=null;campus=null;hide();}
    void update(boolean waiting){busy=waiting;boolean ready=!waiting&&actor!=null&&campus!=null;
        enable(nav,ready&&pending==null);enable(content,ready&&pending==null);retry.setVisibility(pending==null?GONE:VISIBLE);retry.setEnabled(ready&&pending!=null);
        // Refresh after an uncertain mutation is always allowed; it does not replay a write.
        if(pending!=null&&ready)for(int i=0;i<3;i++)nav.getChildAt(i).setEnabled(true);
    }
    private void enable(LinearLayout l,boolean value){for(int i=0;i<l.getChildCount();i++){View v=l.getChildAt(i);if(v instanceof LinearLayout)enable((LinearLayout)v,value);else if(v instanceof Button||v instanceof EditText||v instanceof CheckBox)v.setEnabled(value);}}
    private static Object nullable(JSONObject o,String key)throws Exception{if(!o.has(key))throw NativeStudentGroupProjection.invalid();return o.isNull(key)?null:o.get(key);}
    private static byte[] encode(JSONObject o){return o.toString().getBytes(StandardCharsets.UTF_8);}
    private void clear(){removeCallbacks(expire);content.removeAllViews();}
    private void schedule(Instant deadline){removeCallbacks(expire);postDelayed(expire,Math.max(1,Math.min(30000,deadline.toEpochMilli()-System.currentTimeMillis())));}
    private void list(String which,String beforeId,String beforeAt){
        if(busy||actor==null||campus==null)return;selected=null;view=which;clear();
        try{JSONObject c=new JSONObject().put("action",which);if(beforeId!=null)c.put("beforeId",beforeId).put("beforeAt",beforeAt);String expected=actor;byte[] bytes=encode(c);
            runner.run(()->account.get().studentGroups(expected,bytes),raw->renderGroups(raw,which,expected),"Checking student groups…");
        }catch(Exception e){notice.setText("Group list unavailable.");}
    }
    private void renderGroups(String raw,String which,String expected)throws Exception{
        if(!expected.equals(actor))throw NativeStudentGroupProjection.invalid();JSONArray a=new JSONArray(raw);if(a.length()>20)throw NativeStudentGroupProjection.invalid();
        clear();HashSet<String> ids=new HashSet<>();Instant deadline=Instant.now().plusSeconds(30);String lastId=null,lastAt=null;
        LinearLayout projection=new LinearLayout(activity);projection.setOrientation(VERTICAL);
        for(int i=0;i<a.length();i++){
            JSONObject r=a.getJSONObject(i);Group g=new Group(r,which,actor,campus);if(!ids.add(g.id))throw NativeStudentGroupProjection.invalid();lastId=g.id;lastAt=NativeStudentGroupProjection.text(r.get("createdAt"),20,40);
            LinearLayout item=section(projection);label(item,g.title+"\n"+g.description+"\n"+g.visibility+" · "+g.state);
            if("active".equals(g.state))button(item,"Open group",v->open(g,null,null));
            else if("invited".equals(g.state)){
                if(g.expiry.isBefore(deadline))deadline=g.expiry;
                button(item,"Accept invitation",v->memberAction(g,"accept","active"));button(item,"Decline invitation",v->memberAction(g,"decline","declined"));
            }else if("public".equals(g.visibility))button(item,"Join public group",v->memberAction(g,"join","active"));
            if(!g.owner.equals(actor)&&"public".equals(g.visibility))reportField(item,g.id,null);
        }
        if(a.length()==20){String id=lastId,at=lastAt;button(projection,"Older groups",v->list(which,id,at));}
        content.addView(projection);notice.setText(a.length()==0?"No matching student groups.":"Groups checked.");schedule(deadline);update(busy);
    }
    private void memberAction(Group g,String action,String state){
        try{JSONObject c=new JSONObject().put("action",action).put("groupId",g.id);if("accept".equals(action)||"decline".equals(action))c.put("invitationId",g.invite);submit(c,action,g.id,state,null);}catch(Exception e){notice.setText("Membership request unavailable.");}
    }
    private void createForm(){
        if(busy||pending!=null)return;selected=null;clear();label(content,"Create a course-independent student group");EditText name=field(content,"Group name",100,true),description=field(content,"Description",500,false);CheckBox isPublic=new CheckBox(activity);isPublic.setText("Public discovery at your institution");isPublic.setSaveEnabled(false);content.addView(isPublic);
        button(content,"Create group",v->{try{String title=NativeStudentGroupProjection.text(name.getText().toString().trim(),3,100),desc=NativeStudentGroupProjection.text(description.getText().toString().trim(),3,500);
            submit(new JSONObject().put("action","create").put("title",title).put("description",desc).put("visibility",isPublic.isChecked()?"public":"private").put("creationKey",UUID.randomUUID().toString()),"create",null,"active",null);
        }catch(Exception e){notice.setText("Enter a group name and description.");}});
    }
    private void open(Group g,String beforeId,String beforeAt){
        if(busy||pending!=null||!"active".equals(g.state))return;selected=g;clear();
        try{JSONObject c=new JSONObject().put("action","posts").put("groupId",g.id);if(beforeId!=null)c.put("beforeId",beforeId).put("beforeAt",beforeAt);String expected=actor;byte[] bytes=encode(c);
            runner.run(()->account.get().studentGroups(expected,bytes),raw->renderPosts(raw,g,expected),"Checking group membership…");
        }catch(Exception e){notice.setText("Group discussions unavailable.");}
    }
    private void renderPosts(String raw,Group g,String expected)throws Exception{
        if(!expected.equals(actor)||selected!=g)throw NativeStudentGroupProjection.invalid();JSONArray a=new JSONArray(raw);if(a.length()>20)throw NativeStudentGroupProjection.invalid();
        clear();boolean own=g.owner.equals(actor);HashSet<String> ids=new HashSet<>();LinearLayout projection=new LinearLayout(activity);projection.setOrientation(VERTICAL);
        label(projection,g.title+"\n"+g.description);button(projection,"Refresh group",v->open(g,null,null));
        button(projection,own?"Close group":"Leave group",v->confirm(own?"Close this group for every member?":"Leave this group?",()->memberAction(g,own?"close":"leave",own?"closed":"left")));
        if(own){EditText username=field(projection,"Student username (without @)",24,true);button(projection,"Invite student",v->{try{String handle=username.getText().toString().trim().toLowerCase(java.util.Locale.ROOT);if(handle.isEmpty()||!NativeStudentGroupProjection.handle(handle).equals(handle))throw NativeStudentGroupProjection.invalid();submit(new JSONObject().put("action","invite").put("groupId",g.id).put("handle",handle),"invite",g.id,"invited",null);}catch(Exception e){notice.setText("Enter a valid student username.");}});button(projection,"Manage members and invitations",v->members(g,null,null));}
        else reportField(projection,g.id,null);
        postField(projection,g.id,null);
        if(a.length()==0)label(projection,"No visible discussions.");String lastId=null,lastAt=null;
        for(int i=0;i<a.length();i++){
            JSONObject r=a.getJSONObject(i);String id=NativeStudentGroupProjection.id(r.get("id"));if(!ids.add(id))throw NativeStudentGroupProjection.invalid();NativeStudentGroupProjection.sameGroup(r.get("groupId"),g.id);
            String author=NativeStudentGroupProjection.id(r.get("authorId")),handle=NativeStudentGroupProjection.handle(r.get("handle")),body=NativeStudentGroupProjection.text(r.get("body"),3,2000),parent=NativeStudentGroupProjection.parent(nullable(r,"parentId"),id);Instant date=NativeStudentGroupProjection.time(r.get("createdAt"));lastId=id;lastAt=NativeStudentGroupProjection.text(r.get("createdAt"),20,40);
            LinearLayout item=section(projection);label(item,(handle.isEmpty()?"Student":"@"+handle)+(parent==null?"":" · Reply")+" · "+date+"\n"+body);
            if(parent==null)postField(item,g.id,id);
            if(own||author.equals(actor))button(item,"Hide post",v->confirm("Hide this post and its replies?",()->target("hide",g.id,"postId",id,"hidden")));
            if(!author.equals(actor))reportField(item,g.id,id);
        }
        if(a.length()==20){String id=lastId,at=lastAt;button(projection,"Older discussions",v->open(g,id,at));}content.addView(projection);notice.setText("Membership and discussions checked.");schedule(Instant.now().plusSeconds(30));update(busy);
    }
    private void postField(LinearLayout target,String groupId,String parent){EditText text=field(target,parent==null?"Start a discussion":"Reply",2000,false);button(target,parent==null?"Post":"Send reply",v->{try{String body=NativeStudentGroupProjection.text(text.getText().toString().trim(),3,2000);JSONObject c=new JSONObject().put("action","post").put("groupId",groupId).put("body",body).put("creationKey",UUID.randomUUID().toString());if(parent!=null)c.put("parentId",parent);submit(c,"post",groupId,"posted",null);}catch(Exception e){notice.setText("Enter a discussion or reply.");}});}
    private void reportField(LinearLayout target,String groupId,String post){EditText reason=field(target,post==null?"Group report reason":"Post report reason",1000,false);button(target,post==null?"Report group":"Report post",v->{try{String why=NativeStudentGroupProjection.text(reason.getText().toString().trim(),10,1000);JSONObject c=new JSONObject().put("action","report").put("groupId",groupId).put("reason",why);if(post!=null)c.put("postId",post);submit(c,"report",groupId,"reported",null);}catch(Exception e){notice.setText("Provide a reason of at least ten characters.");}});}
    private void target(String action,String groupId,String key,String id,String state){try{submit(new JSONObject().put("action",action).put("groupId",groupId).put(key,id),action,groupId,state,id);}catch(Exception e){notice.setText("Group operation unavailable.");}}
    private void members(Group g,String beforeId,String beforeAt){
        if(busy||pending!=null||!g.owner.equals(actor))return;clear();
        try{JSONObject c=new JSONObject().put("action","members").put("groupId",g.id);if(beforeId!=null)c.put("beforeId",beforeId).put("beforeAt",beforeAt);String expected=actor;byte[] bytes=encode(c);runner.run(()->account.get().studentGroups(expected,bytes),raw->renderMembers(raw,g,expected),"Checking members…");}catch(Exception e){notice.setText("Member roster unavailable.");}
    }
    private void renderMembers(String raw,Group g,String expected)throws Exception{
        if(!expected.equals(actor)||selected!=g||!g.owner.equals(actor))throw NativeStudentGroupProjection.invalid();JSONArray a=new JSONArray(raw);if(a.length()>20)throw NativeStudentGroupProjection.invalid();clear();LinearLayout projection=new LinearLayout(activity);projection.setOrientation(VERTICAL);HashSet<String> ids=new HashSet<>();button(projection,"Back to discussions",v->open(g,null,null));label(projection,"Members and invitations");String lastId=null,lastAt=null;
        for(int i=0;i<a.length();i++){JSONObject r=a.getJSONObject(i);String id=NativeStudentGroupProjection.id(r.get("id"));if(!ids.add(id)||id.equals(actor))throw NativeStudentGroupProjection.invalid();NativeStudentGroupProjection.sameGroup(r.get("groupId"),g.id);String handle=NativeStudentGroupProjection.handle(r.get("handle")),state=NativeStudentGroupProjection.choice(r.get("state"),"active","invited");NativeStudentGroupProjection.time(r.get("createdAt"));lastId=id;lastAt=NativeStudentGroupProjection.text(r.get("createdAt"),20,40);label(projection,(handle.isEmpty()?"Student":"@"+handle)+" · "+state);button(projection,"invited".equals(state)?"Cancel invitation":"Remove member",v->confirm("Remove this student's access or invitation?",()->target("remove",g.id,"memberId",id,"removed")));}
        if(a.length()==0)label(projection,"No other members or invitations.");if(a.length()==20){String id=lastId,at=lastAt;button(projection,"Older members",v->members(g,id,at));}content.addView(projection);notice.setText("Member roster checked.");schedule(Instant.now().plusSeconds(30));update(busy);
    }
    private void confirm(String prompt,Runnable action){final Group group=selected;final String expected=actor;new AlertDialog.Builder(activity).setMessage(prompt).setNegativeButton("Cancel",null).setPositiveButton("Confirm",(d,w)->{if(!busy&&pending==null&&group!=null&&selected==group&&expected!=null&&expected.equals(actor))action.run();}).show();}
    private void submit(JSONObject c,String action,String group,String status,String target){if(busy||pending!=null||actor==null)return;pending=new Pending(c,action,group,status,target);send();}
    private void send(){
        if(busy||pending==null||actor==null)return;final Pending p=pending;final String expected=actor;final byte[] copy=p.bytes.clone();clear();selected=null;
        runner.run(()->{try{return account.get().studentGroups(expected,copy);}catch(NativeAccountClient.Denied e){if(e.status==403||e.status==409||e.status==422||e.status==429)return "denied:"+e.status;throw e;}finally{Arrays.fill(copy,(byte)0);}},raw->{
            if(pending!=p||!expected.equals(actor))throw NativeStudentGroupProjection.invalid();
            if(raw.startsWith("denied:")){p.erase();pending=null;notice.setText("Operation denied or changed. Refresh memberships before another request.");update(false);return;}
            JSONObject r=new JSONObject(raw);
            if("create".equals(p.action)){
                Group g=new Group(r,"mine",actor,campus);if(!actor.equals(g.owner))throw NativeStudentGroupProjection.invalid();JSONObject submitted=new JSONObject(new String(p.bytes,StandardCharsets.UTF_8));if(!g.title.equals(submitted.getString("title"))||!g.description.equals(submitted.getString("description"))||!g.visibility.equals(submitted.getString("visibility")))throw NativeStudentGroupProjection.invalid();
            }else{NativeStudentGroupProjection.mutation(r.get("groupId"),p.group,r.get("status"),p.status);if("remove".equals(p.action)&&!NativeStudentGroupProjection.id(r.get("memberId")).equals(p.target)||"hide".equals(p.action)&&!NativeStudentGroupProjection.id(r.get("id")).equals(p.target))throw NativeStudentGroupProjection.invalid();if("post".equals(p.action)||"report".equals(p.action))NativeStudentGroupProjection.id(r.get("id"));}
            p.erase();pending=null;notice.setText("Server confirmed: "+p.status+". Refresh memberships to see current state.");update(false);
        },"Submitting group request…");
    }
}
