package org.worthkind.studentcreators;

import android.app.Activity;
import android.view.View;
import android.widget.ArrayAdapter;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.Spinner;
import android.widget.TextView;
import android.text.InputFilter;
import org.json.JSONArray;
import org.json.JSONObject;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.HashSet;
import java.util.UUID;
import java.util.function.Supplier;

/** Native creator text workspace. The existing server owns publication, moderation,
 * visibility and actor eligibility. Retrying an uncertain mutation reuses exact bytes. */
final class NativeTextPostPanel extends LinearLayout {
    interface Runner {void run(NativeAccountActivity.Work work, NativeAccountActivity.Success success, String loading);}
    private static final String[] CATEGORIES={"stories","entertainment","campus","events","projects","skills","technology","education","other"};
    private static final String[] VISIBILITY={"students","public","private"};
    private static final String[] STATES={"draft","in_review","rejected","published","taken_down"};
    private final Supplier<NativeAccountClient> account;
    private final Runner runner;
    private final LinearLayout rows,editor;
    private final TextView notice;
    private final EditText search,title,body;
    private final Spinner category,visibility;
    private final CheckBox rights;
    private final Button own,discover,save,cancel,retry;
    private String actor,editingId;
    private int editingVersion;
    private Pending pending;
    private boolean busy;
    private static final class Pending {
        final byte[] bytes;final String id,status;final int version;
        Pending(byte[] bytes,String id,String status,int version){this.bytes=bytes;this.id=id;this.status=status;this.version=version;}
        void erase(){Arrays.fill(bytes,(byte)0);}
    }
    NativeTextPostPanel(Activity context,Supplier<NativeAccountClient> account,Runner runner){
        super(context);this.account=account;this.runner=runner;setOrientation(VERTICAL);setSaveEnabled(false);
        TextView heading=new TextView(context);heading.setText("Creator text posts");heading.setTextSize(20);addView(heading);
        notice=new TextView(context);notice.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);addView(notice);
        own=button(this,"Your text posts",v->load(false));
        search=field(this,"Search published posts",80,true);
        discover=button(this,"Discover text posts",v->load(true));
        editor=new LinearLayout(context);editor.setOrientation(VERTICAL);addView(editor);
        title=field(editor,"Post title",160,true);body=field(editor,"Original post",4000,false);
        category=spinner(editor,"Category",CATEGORIES);visibility=spinner(editor,"Visibility",VISIBILITY);
        rights=new CheckBox(context);rights.setText("I own or have permission to publish this work");rights.setSaveEnabled(false);editor.addView(rights);
        save=button(editor,"Save draft",v->save());cancel=button(editor,"Cancel edit",v->clearEditor());
        retry=button(this,"Retry the same unconfirmed request",v->sendPending());
        rows=new LinearLayout(context);rows.setOrientation(VERTICAL);addView(rows);
        setVisibility(GONE);update(false);
    }
    private Button button(LinearLayout parent,String text,OnClickListener click){Button b=new Button(getContext());b.setText(text);b.setOnClickListener(click);parent.addView(b);return b;}
    private EditText field(LinearLayout parent,String hint,int limit,boolean single){EditText e=new EditText(getContext());e.setHint(hint);e.setContentDescription(hint);e.setSingleLine(single);e.setFilters(new InputFilter[]{new InputFilter.LengthFilter(limit)});e.setSaveEnabled(false);e.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO);parent.addView(e);return e;}
    private Spinner spinner(LinearLayout parent,String label,String[] items){TextView name=new TextView(getContext());name.setText(label);parent.addView(name);Spinner s=new Spinner(getContext());s.setContentDescription(label);s.setSaveEnabled(false);ArrayAdapter<String> adapter=new ArrayAdapter<>(getContext(),android.R.layout.simple_spinner_item,items);adapter.setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item);s.setAdapter(adapter);parent.addView(s);return s;}
    void showFor(String user,boolean eligible){
        if(actor!=null&&!actor.equals(user))reset();actor=user;
        if(!eligible){hide();return;}setVisibility(VISIBLE);
        notice.setText(pending==null?"Original content is independently reviewed before publication.":"A previous result is unconfirmed. Retry the same request before editing.");update(busy);
    }
    void hide(){rows.removeAllViews();clearEditor();search.setText("");notice.setText("");setVisibility(GONE);}
    void reset(){if(pending!=null)pending.erase();pending=null;actor=null;hide();}
    void update(boolean waiting){busy=waiting;boolean ready=!waiting&&actor!=null;boolean edit=ready&&pending==null;
        own.setEnabled(edit);discover.setEnabled(edit);search.setEnabled(edit);save.setEnabled(edit);cancel.setEnabled(edit);title.setEnabled(edit);body.setEnabled(edit);category.setEnabled(edit);visibility.setEnabled(edit);rights.setEnabled(edit);
        retry.setVisibility(pending==null?GONE:VISIBLE);retry.setEnabled(ready&&pending!=null);setRowEnabled(rows,edit);
    }
    private void setRowEnabled(LinearLayout container,boolean enabled){for(int i=0;i<container.getChildCount();i++){View v=container.getChildAt(i);if(v instanceof LinearLayout)setRowEnabled((LinearLayout)v,enabled);else if(v instanceof Button||v instanceof EditText)v.setEnabled(enabled);}}
    private void clearEditor(){editingId=null;editingVersion=0;title.setText("");body.setText("");category.setSelection(0);visibility.setSelection(0);rights.setChecked(false);save.setText("Save draft");}
    private static byte[] encode(JSONObject object){return object.toString().getBytes(StandardCharsets.UTF_8);}
    private void load(boolean discovery){
        if(busy||pending!=null||actor==null)return;
        rows.removeAllViews();
        try{JSONObject command=new JSONObject().put("action",discovery?"discover":"own");if(discovery){String q=search.getText().toString().trim();if(q.length()==1){notice.setText("Search requires at least two characters.");return;}command.put("q",q);}
            byte[] bytes=encode(command);runner.run(()->account.get().textPosts(bytes),raw->render(raw,discovery),"Loading text posts…");
        }catch(Exception e){notice.setText("Text posts are unavailable.");}
    }
    private static boolean contains(String[] list,String v){return Arrays.asList(list).contains(v);}
    private void render(String raw,boolean discovery)throws Exception{
        JSONArray list=new JSONArray(raw);if(list.length()>(discovery?24:50))throw new IOException("Invalid list");
        HashSet<String> seen=new HashSet<>();rows.removeAllViews();
        LinearLayout projected=new LinearLayout(getContext());projected.setOrientation(VERTICAL);
        for(int i=0;i<list.length();i++){
            JSONObject p=list.getJSONObject(i);String id=p.getString("id"),creator=p.getString("creatorId"),state=p.getString("status"),cat=p.getString("category"),vis=p.getString("visibility"),headline=p.getString("title"),handle=p.getString("handle");
            long price=NativeTextAccessProjection.price(p.get("priceKobo"),vis);
            boolean allowed=NativeTextAccessProjection.access(discovery,price,p.opt("accessAvailable"));
            final String text=NativeTextAccessProjection.body(allowed,p.has("body"),p.opt("body"));
            Object v=p.get("version");if(!(v instanceof Integer||v instanceof Long))throw new IOException("Invalid version");long version=((Number)v).longValue();
            if(!NativeAccountTransport.ID.matcher(id).matches()||!NativeAccountTransport.ID.matcher(creator).matches()||!seen.add(id)||version<1||version>2147483646||!contains(STATES,state)||!contains(CATEGORIES,cat)||!contains(VISIBILITY,vis)||headline.length()>160||text.length()>4000||!handle.matches("[a-z][a-z0-9_]{2,23}")||(!discovery&&!creator.equals(actor))||(discovery&&(!state.equals("published")||vis.equals("private"))))throw new IOException("Invalid post");
            LinearLayout item=new LinearLayout(getContext());item.setOrientation(VERTICAL);projected.addView(item);
            TextView detail=new TextView(getContext());detail.setText(headline+"\n@"+handle+" · "+cat+" · "+state+" · "+(price==0?"Free":NativeFinanceProjection.money(java.math.BigInteger.valueOf(price)))+"\n"+(allowed?text:"Viewing access required. No native payment action is enabled."));item.addView(detail);
            int currentVersion=(int)version;
            if(!discovery){
                if(state.equals("draft")||state.equals("rejected"))button(item,"Edit draft",view->{editingId=id;editingVersion=currentVersion;title.setText(headline);body.setText(text);category.setSelection(Arrays.asList(CATEGORIES).indexOf(cat));visibility.setSelection(Arrays.asList(VISIBILITY).indexOf(vis));rights.setChecked(false);save.setText("Save draft changes");});
                if(state.equals("draft"))button(item,"Submit for independent review",view->target("submit",id,currentVersion,null));
                if(!state.equals("taken_down")){EditText reason=field(item,"Removal reason",1000,false);button(item,"Remove post",view->target("remove",id,currentVersion,reason.getText().toString().trim()));}
            }
        }
        rows.addView(projected);notice.setText(list.length()==0?(discovery?"No published text posts found.":"No text posts yet."):"Text posts loaded.");update(busy);
    }
    private void save(){if(busy||pending!=null)return;try{
        String t=title.getText().toString().trim(),b=body.getText().toString().trim();if(t.length()<3||b.length()<3||!rights.isChecked()){notice.setText("Provide a title, original text and rights confirmation.");return;}
        JSONObject c=new JSONObject().put("action",editingId==null?"create":"edit").put("key",UUID.randomUUID().toString()).put("title",t).put("body",b).put("category",category.getSelectedItem().toString()).put("visibility",visibility.getSelectedItem().toString()).put("rightsAttested",true);
        if(editingId!=null)c.put("id",editingId).put("version",editingVersion);
        pending=new Pending(encode(c),editingId,"draft",editingId==null?1:editingVersion+1);sendPending();
    }catch(Exception e){notice.setText("Draft could not be prepared.");}}
    private void target(String action,String id,int version,String reason){if(busy||pending!=null)return;try{
        JSONObject c=new JSONObject().put("action",action).put("key",UUID.randomUUID().toString()).put("id",id).put("version",version);
        if(action.equals("remove")){if(reason==null||reason.length()<5){notice.setText("Enter a removal reason of at least five characters.");return;}c.put("reason",reason);}
        pending=new Pending(encode(c),id,action.equals("submit")?"in_review":"taken_down",version+1);sendPending();
    }catch(Exception e){notice.setText("Request could not be prepared.");}}
    private void sendPending(){if(busy||pending==null)return;final Pending attempt=pending;final byte[] copy=attempt.bytes.clone();
        runner.run(()->{try{return account.get().textPosts(copy);}catch(NativeAccountClient.Denied e){if(e.status==403||e.status==404||e.status==409||e.status==422)return "denied:"+e.status;throw e;}finally{Arrays.fill(copy,(byte)0);}},raw->{
            if(pending!=attempt)return;
            if(raw.startsWith("denied:")){pending.erase();pending=null;notice.setText("Change denied or conflicted. Refresh your posts before continuing.");update(false);return;}
            JSONObject result=new JSONObject(raw);String id=result.getString("id");Object version=result.get("version");if(!NativeAccountTransport.ID.matcher(id).matches()||(attempt.id!=null&&!attempt.id.equals(id))||!attempt.status.equals(result.getString("status"))||!(version instanceof Integer||version instanceof Long)||((Number)version).longValue()!=attempt.version)throw new IOException("Unconfirmed post change");
            pending.erase();pending=null;clearEditor();rows.removeAllViews();notice.setText("Confirmed: "+attempt.status+". Refresh your posts to see the latest state.");update(false);
        },"Submitting creator request…");
    }
}
