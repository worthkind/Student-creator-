package org.worthkind.studentcreators;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.text.InputFilter;
import android.text.InputType;
import android.view.View;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import org.json.JSONArray;
import org.json.JSONObject;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

/** Internal native invited account screen. Authentication and identity decisions
 * come from the same hosted web API. Private data is never stored in Bundles. */
public final class NativeAccountActivity extends Activity {
    private static final int PICK_EVIDENCE=41;
    private final ExecutorService executor=Executors.newSingleThreadExecutor();
    private NativeAccountClient client;
    private NativeTextPostPanel textPosts;
    private NativeStudentGroupsPanel studentGroups;
    private LinearLayout form, privatePanel, actionPanel;
    private EditText email,password;
    private TextView status,accountText,fileText,liveText,campusText,financeText;
    private final Runnable expireFinance=()->{if(financeText!=null)financeText.setText("Financial records not current. Refresh to check.");};
    private final Runnable expireLive=()->{if(liveText!=null)liveText.setText("Broadcast availability is unconfirmed. Refresh to check.");};
    private final Runnable expireCampus=()->{if(campusText!=null)campusText.setText("Campus board availability is unconfirmed. Refresh to check.");};
    private Button signIn,refresh,logout,upload;
    private Future<?> pending;
    private int generation;
    private boolean visible,busy;
    private Uri selectedFile;
    private String selectedRequest,activeCampusId;
    private final ArrayList<String> eligibleRequests=new ArrayList<>();
    private static final class AndroidDecoder implements NativeAccountClient.Decoder {
        @Override public NativeAccountClient.SessionEnvelope session(String json)throws IOException{
            try{JSONObject o=new JSONObject(json);Object expiry=o.get("expiresIn");if(!(expiry instanceof Integer||expiry instanceof Long))throw new IOException("Invalid session response");return new NativeAccountClient.SessionEnvelope(o.getString("accessToken"),o.getString("userId"),((Number)expiry).longValue());}catch(Exception e){throw new IOException("Invalid session response");}
        }
        @Override public String accountUser(String json)throws IOException{try{return new JSONObject(json).getString("userId");}catch(Exception e){throw new IOException("Invalid account response");}}
        @Override public boolean confirmed(String json,String property)throws IOException{try{return Boolean.TRUE.equals(new JSONObject(json).get(property));}catch(Exception e){throw new IOException("Unconfirmed request");}}
    }
    @Override public void onCreate(Bundle state){
        super.onCreate(state);
        if(!BuildConfig.NATIVE_ACCOUNT_ENABLED){finish();return;}
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        ScrollView scroll=new ScrollView(this);LinearLayout content=new LinearLayout(this);content.setOrientation(LinearLayout.VERTICAL);
        int pad=(int)(16*getResources().getDisplayMetrics().density);content.setPadding(pad,pad,pad,pad);
        content.setOnApplyWindowInsetsListener((v,insets)->{v.setPadding(pad+insets.getSystemWindowInsetLeft(),pad+insets.getSystemWindowInsetTop(),pad+insets.getSystemWindowInsetRight(),pad+insets.getSystemWindowInsetBottom());return insets.consumeSystemWindowInsets();});
        TextView heading=new TextView(this);heading.setText("Student account");heading.setTextSize(24);if(Build.VERSION.SDK_INT>=28)heading.setAccessibilityHeading(true);content.addView(heading);
        status=new TextView(this);status.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);content.addView(status);
        form=new LinearLayout(this);form.setOrientation(LinearLayout.VERTICAL);content.addView(form);
        email=new EditText(this);email.setHint("Invited email address");email.setContentDescription("Invited email address");email.setSingleLine();email.setInputType(InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS);email.setFilters(new InputFilter[]{new InputFilter.LengthFilter(254)});email.setSaveEnabled(false);email.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO);form.addView(email);
        password=new EditText(this);password.setHint("Password");password.setContentDescription("Password");password.setSingleLine();password.setInputType(InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_VARIATION_PASSWORD);password.setFilters(new InputFilter[]{new InputFilter.LengthFilter(128)});password.setSaveEnabled(false);password.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO);form.addView(password);
        signIn=button(form,"Sign in",v->signIn());
        privatePanel=new LinearLayout(this);privatePanel.setOrientation(LinearLayout.VERTICAL);content.addView(privatePanel);
        accountText=new TextView(this);accountText.setTextIsSelectable(false);privatePanel.addView(accountText);
        refresh=button(privatePanel,"Refresh private account",v->load());
        logout=button(privatePanel,"Sign out",v->signOut());
        actionPanel=new LinearLayout(this);actionPanel.setOrientation(LinearLayout.VERTICAL);privatePanel.addView(actionPanel);
        liveText=new TextView(this);liveText.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);privatePanel.addView(liveText);
        campusText=new TextView(this);campusText.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);privatePanel.addView(campusText);
        financeText=new TextView(this);financeText.setTextIsSelectable(false);financeText.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);privatePanel.addView(financeText);
        fileText=new TextView(this);privatePanel.addView(fileText);
        upload=button(privatePanel,"Submit selected document",v->submitEvidence());
        studentGroups=new NativeStudentGroupsPanel(this,()->client,this::run);privatePanel.addView(studentGroups);
        textPosts=new NativeTextPostPanel(this,()->client,this::run);privatePanel.addView(textPosts);
        button(content,"Back to discovery",v->finish());
        scroll.addView(content);setContentView(scroll);
        try{client=new NativeAccountClient(new NativeAccountTransport(BuildConfig.CATALOG_ORIGIN),new AndroidDecoder(),System::currentTimeMillis);}catch(RuntimeException e){client=null;}
        update();if(client==null)status.setText("This internal build has no approved account connection.");
    }
    private Button button(LinearLayout parent,String title,View.OnClickListener action){Button b=new Button(this);b.setText(title);b.setOnClickListener(action);parent.addView(b);return b;}
    private void update(){if(form==null)return;boolean signed=client!=null&&client.signedIn();form.setVisibility(signed?View.GONE:View.VISIBLE);privatePanel.setVisibility(signed?View.VISIBLE:View.GONE);signIn.setEnabled(client!=null&&!busy);refresh.setEnabled(!busy);logout.setEnabled(!busy);email.setEnabled(!busy);password.setEnabled(!busy);upload.setEnabled(!busy&&selectedFile!=null&&eligibleRequests.contains(selectedRequest));for(int i=0;i<actionPanel.getChildCount();i++)actionPanel.getChildAt(i).setEnabled(!busy);if(textPosts!=null)textPosts.update(busy);if(studentGroups!=null)studentGroups.update(busy);}
    private void clearPrivate(){activeCampusId=null;if(financeText!=null){financeText.removeCallbacks(expireFinance);financeText.setText("");}if(campusText!=null){campusText.removeCallbacks(expireCampus);campusText.setText("");}if(liveText!=null){liveText.removeCallbacks(expireLive);liveText.setText("");}eligibleRequests.clear();if(accountText!=null)accountText.setText("");if(actionPanel!=null)actionPanel.removeAllViews();if(fileText!=null)fileText.setText("");if(textPosts!=null)textPosts.hide();if(studentGroups!=null)studentGroups.hide();}
    private void clearFile(){selectedFile=null;selectedRequest=null;if(fileText!=null)fileText.setText("");}
    @Override protected void onStart(){super.onStart();visible=true;if(client!=null&&client.signedIn())load();}
    @Override protected void onStop(){visible=false;generation++;if(pending!=null)pending.cancel(true);busy=false;clearPrivate();if(password!=null)password.setText("");if(client!=null&&!client.signedIn())client.discard();super.onStop();}
    @Override protected void onDestroy(){generation++;if(client!=null)client.discard();if(textPosts!=null)textPosts.reset();if(studentGroups!=null)studentGroups.reset();clearFile();executor.shutdownNow();super.onDestroy();}
    interface Work{String run()throws Exception;}
    interface Success{void apply(String value)throws Exception;}
    private void run(Work work,Success success,String loading){
        if(busy||client==null||!visible)return;busy=true;final int attempt=++generation;status.setText(loading);update();
        pending=executor.submit(()->{String result=null;boolean failed=false;try{result=work.run();}catch(Exception e){failed=true;}final String value=result;final boolean error=failed;runOnUiThread(()->{
            if(!visible||generation!=attempt||isFinishing())return;busy=false;
            try{if(error)throw new IOException("Unconfirmed request");success.apply(value);}catch(Exception e){clearPrivate();if(!client.signedIn()){clearFile();textPosts.reset();studentGroups.reset();}status.setText("Request could not be confirmed. Check connectivity and refresh before retrying.");}update();
        });});
    }
    private void signIn(){
        if(client==null)return;textPosts.reset();studentGroups.reset();String address=email.getText().toString().trim(),secret=password.getText().toString();password.setText("");
        final byte[] body;try{if(address.length()>254||secret.getBytes(StandardCharsets.UTF_8).length>128||secret.length()<12)throw new IOException("Invalid credentials");body=new JSONObject().put("email",address).put("password",secret).toString().getBytes(StandardCharsets.UTF_8);}catch(Exception e){status.setText("Enter your invited email and password.");return;}
        run(()->{try{client.signIn(body);return client.account();}finally{Arrays.fill(body,(byte)0);}},value->{email.setText("");render(value);},"Checking invited account…");
    }
    private void load(){if(client==null||!client.signedIn())return;clearPrivate();run(client::account,this::render,"Checking private account…");}
    private void signOut(){clearPrivate();clearFile();textPosts.reset();studentGroups.reset();run(()->client.logout()?"confirmed":"uncertain",v->{status.setText("confirmed".equals(v)?"Signed out.":"Signed out on this device. Remote revocation was not confirmed.");},"Signing out…");}
    private void render(String json)throws Exception{
        JSONObject data=new JSONObject(json);Object eligible=data.get("student"),staff=data.get("admin");if(!(eligible instanceof Boolean)||!(staff instanceof Boolean))throw new IOException("Invalid account state");
        JSONArray requests=data.getJSONArray("requests"),drafts=data.getJSONArray("drafts");if(requests.length()>20||drafts.length()>100)throw new IOException("Invalid account state");
        clearPrivate();StringBuilder summary=new StringBuilder();JSONObject profile=data.optJSONObject("profile");
        if(profile!=null)summary.append(profile.optString("displayName","Student")).append('\n');
        summary.append(Boolean.TRUE.equals(eligible)?"Verified student membership is current.":"Student membership is not currently verified.");
        if(Boolean.TRUE.equals(staff))summary.append("\nStaff capabilities are managed independently.");
        summary.append("\n\nPrivate verification requests\n");
        if(requests.length()==0)summary.append("No verification requests recorded.\n");
        if(requests.length()==0&&profile==null)button(actionPanel,"Initialize invited verification",v->run(()->{client.initializeIdentity();return client.account();},this::render,"Initializing private request…"));
        boolean latestManualSeen=false;
        for(int i=0;i<requests.length();i++){
            JSONObject r=requests.getJSONObject(i);String id=r.getString("id"),method=r.getString("method"),state=r.getString("status"),expiresAt=r.getString("expiresAt");
            if(!NativeAccountTransport.ID.matcher(id).matches()||!Arrays.asList("pending","approved","rejected","revoked").contains(state)||!Arrays.asList("manual_id","school_email").contains(method))throw new IOException("Invalid request state");
            boolean expires=Instant.parse(expiresAt).toEpochMilli()<=System.currentTimeMillis();
            String evidence=r.has("evidenceState")&&!r.isNull("evidenceState")?r.getString("evidenceState"):null;
            String label=evidence==null?(r.has("evidenceState")?"No evidence recorded":"Evidence status unavailable"):
                "reserved".equals(evidence)?"Reserved: retry the same file":"quarantined".equals(evidence)?"Scanning": "clean".equals(evidence)?"Awaiting human review":"malicious".equals(evidence)?"Evidence blocked":"inconclusive".equals(evidence)?"Scan unconfirmed":"Evidence status unavailable";
            summary.append("• ").append(state).append(expires?" · expired":"").append(" · ").append(label).append('\n');
            if("manual_id".equals(method)&&!latestManualSeen){
                latestManualSeen=true;
                // Account requests are server-sorted newest first. The actual
                // replacement policy and evidence supersession remain server-owned.
                if(profile!=null&&!Boolean.TRUE.equals(eligible)&&!Boolean.TRUE.equals(staff)&&r.has("evidenceState")&&
                    ("rejected".equals(state)||"pending".equals(state)&&(expires||Arrays.asList("reserved","malicious","inconclusive").contains(evidence)))){
                    button(actionPanel,"Request replacement evidence (if enabled)",v->confirmReplacement(id));
                }
            }
            if("manual_id".equals(method)&&"pending".equals(state)&&!expires&&(evidence==null||"reserved".equals(evidence))){eligibleRequests.add(id);button(actionPanel,"Select ID for request "+id.substring(0,8),v->pick(id));}
        }
        summary.append("\nCreator drafts\n");if(drafts.length()==0)summary.append("No drafts recorded.");
        for(int i=0;i<drafts.length();i++){JSONObject d=drafts.getJSONObject(i);String title=d.getString("title"),state=d.getString("status");if(title.length()>160||state.length()>30)throw new IOException("Invalid draft state");summary.append("• ").append(title).append(" · ").append(state).append('\n');}
        if(Boolean.TRUE.equals(eligible))button(actionPanel,"Check live creator broadcasts",v->{liveText.removeCallbacks(expireLive);liveText.setText("");run(client::liveBroadcasts,this::renderLiveBroadcasts,"Checking live broadcasts…");});
        if(Boolean.TRUE.equals(eligible)&&profile!=null){Object campus=profile.opt("institutionId");if(campus instanceof String&&NativeAccountTransport.ID.matcher((String)campus).matches()){activeCampusId=(String)campus;button(actionPanel,"Browse campus marketplace",v->browseCampus("listing"));button(actionPanel,"Browse campus events",v->browseCampus("event"));}}
        if(profile!=null){button(actionPanel,"View purchase history",v->browseFinance(false));button(actionPanel,"View creator earnings and payout history",v->browseFinance(true));}
        accountText.setText(summary.toString());studentGroups.showFor(data.getString("userId"),activeCampusId,Boolean.TRUE.equals(eligible));textPosts.showFor(data.getString("userId"),Boolean.TRUE.equals(eligible));status.setText("Account status loaded. Uploading a document does not verify membership.");
        if(selectedFile!=null&&eligibleRequests.contains(selectedRequest))fileText.setText("Document selected. Submit to send privately.");else clearFile();
    }
    private void browseFinance(boolean earnings){
        financeText.removeCallbacks(expireFinance);financeText.setText("");
        run(earnings?client::payoutHistory:client::purchaseHistory,json->renderFinance(json,earnings),"Checking financial records…");
    }
    private void renderFinance(String json,boolean earnings)throws Exception{
        JSONObject data=new JSONObject(json);StringBuilder out=new StringBuilder();java.util.HashSet<String> ids=new java.util.HashSet<>();
        java.text.DateFormat date=java.text.DateFormat.getDateTimeInstance(java.text.DateFormat.MEDIUM,java.text.DateFormat.SHORT);
        if(earnings){
            JSONObject balance=data.getJSONObject("balance");
            if(NativeFinanceProjection.bool(data.get("transferEnabled"))||NativeFinanceProjection.bool(balance.get("transferEnabled")))throw NativeFinanceProjection.invalid();
            java.math.BigInteger cleared=NativeFinanceProjection.exactKobo(balance.get("clearedKobo"),true),reserved=NativeFinanceProjection.exactKobo(balance.get("reservedKobo"),false),available=NativeFinanceProjection.exactKobo(balance.get("availableKobo"),false);
            NativeFinanceProjection.validateBalance(cleared,reserved,available);
            out.append("Creator earnings at last check\nCleared: ").append(NativeFinanceProjection.money(cleared)).append("\nReserved: ").append(NativeFinanceProjection.money(reserved)).append("\nAvailable to request: ").append(NativeFinanceProjection.money(available)).append("\nWithdrawal requires review. Test funds excluded.\n\nPayout requests (latest 50)\n");
            JSONArray rows=data.getJSONArray("items");if(rows.length()>50)throw NativeFinanceProjection.invalid();if(rows.length()==0)out.append("No payout requests returned.\n");
            for(int i=0;i<rows.length();i++){
                JSONObject r=rows.getJSONObject(i);String id=NativeFinanceProjection.id(r.get("id"));if(!ids.add(id))throw NativeFinanceProjection.invalid();
                long amount=NativeFinanceProjection.integerKobo(r.get("amount_kobo"),1);String label=NativeFinanceProjection.payoutLabel(r.get("state"),r.isNull("transfer_status")?null:r.get("transfer_status"),r.isNull("bank_state")?null:r.get("bank_state"));
                out.append("\n").append(NativeFinanceProjection.money(java.math.BigInteger.valueOf(amount))).append(" · ").append(label).append("\n").append(date.format(java.util.Date.from(NativeFinanceProjection.timestamp(r.get("created_at"))))).append("\nRequest ID: ").append(id).append("\n");
            }
            out.append("\nRead-only. No native withdrawal or bank transfer action is enabled.");
        }else{
            JSONArray rows=data.getJSONArray("orders");boolean truncated=NativeFinanceProjection.bool(data.get("truncated"));if(rows.length()>100||truncated&&rows.length()!=100)throw NativeFinanceProjection.invalid();
            out.append("Purchase history at last check\n");if(rows.length()==0)out.append("No purchases returned.\n");
            for(int i=0;i<rows.length();i++){
                JSONObject r=rows.getJSONObject(i);String id=NativeFinanceProjection.id(r.get("id"));NativeFinanceProjection.id(r.get("contentId"));if(!ids.add(id))throw NativeFinanceProjection.invalid();
                NativeFinanceProjection.choice(r.get("currency"),"NGN");long amount=NativeFinanceProjection.integerKobo(r.get("amountKobo"),20000);
                String label=NativeFinanceProjection.purchaseLabel(r.get("environment"),r.get("status"),r.get("accessRecorded"));
                out.append("\n").append(NativeFinanceProjection.money(java.math.BigInteger.valueOf(amount))).append(" · ").append(label).append("\n").append(date.format(java.util.Date.from(NativeFinanceProjection.timestamp(r.get("createdAt"))))).append("\nOrder ID: ").append(id).append("\n");
            }
            if(truncated)out.append("\nShowing the latest 100 orders.");out.append("\nRead-only purchase records. Not a content access grant or a checkout.");
        }
        financeText.setText(out.toString());financeText.removeCallbacks(expireFinance);financeText.postDelayed(expireFinance,30000);status.setText("Financial records checked.");
    }
    private void browseCampus(String kind){
        String campus=activeCampusId;if(campus==null)return;campusText.removeCallbacks(expireCampus);campusText.setText("");run(()->client.campusBoard(kind),json->renderCampus(json,kind,campus),"Checking campus board…");
    }
    private static String campusString(JSONObject row,String key,int max)throws Exception{
        Object value=row.get(key);if(!(value instanceof String)||((String)value).length()>max)throw new IOException("Invalid campus entry");return (String)value;
    }
    private void renderCampus(String json,String kind,String expectedCampus)throws Exception{
        if(!expectedCampus.equals(activeCampusId))throw new IOException("Campus changed");
        JSONArray rows=new JSONArray(json);if(rows.length()>20)throw new IOException("Invalid campus board");
        long now=System.currentTimeMillis(),deadline=now+30000;int count=0;java.util.HashSet<String> ids=new java.util.HashSet<>();
        StringBuilder text=new StringBuilder("listing".equals(kind)?"Campus marketplace at last check\n":"Campus events at last check\n");
        java.text.NumberFormat currency=java.text.NumberFormat.getCurrencyInstance(java.util.Locale.forLanguageTag("en-NG"));currency.setCurrency(java.util.Currency.getInstance("NGN"));
        java.text.DateFormat date=java.text.DateFormat.getDateTimeInstance(java.text.DateFormat.MEDIUM,java.text.DateFormat.SHORT);
        for(int i=0;i<rows.length();i++){
            JSONObject row=rows.getJSONObject(i);String id=campusString(row,"id",36),owner=campusString(row,"ownerId",36),campus=campusString(row,"campusId",36);
            if(!NativeAccountTransport.ID.matcher(id).matches()||!NativeAccountTransport.ID.matcher(owner).matches()||!expectedCampus.equals(campus)||!ids.add(id)||!kind.equals(campusString(row,"kind",8))||!"approved".equals(campusString(row,"status",12)))throw new IOException("Invalid campus entry");
            long end=Instant.parse(campusString(row,"expiresAt",40)).toEpochMilli();if(end<=now)continue;
            String title=campusString(row,"title",120),description=campusString(row,"description",2000),name=campusString(row,"displayName",60),handle=campusString(row,"handle",24);
            text.append("• ").append(title).append("\n  ").append(name);if(!handle.isEmpty())text.append(" · @").append(handle);text.append("\n  ").append(description).append('\n');
            if("listing".equals(kind)){
                Object p=row.get("priceKobo");if(!(p instanceof Integer||p instanceof Long)||((Number)p).longValue()<0||((Number)p).longValue()>1000000000L||!row.isNull("startsAt")||!row.isNull("venue"))throw new IOException("Invalid asking price");
                long kobo=((Number)p).longValue();text.append("  ").append(kobo==0?"Free":currency.format(java.math.BigDecimal.valueOf(kobo,2))).append(" · Asking price only\n");
            }else{
                if(!row.isNull("priceKobo"))throw new IOException("Invalid event");long start=Instant.parse(campusString(row,"startsAt",40)).toEpochMilli();if(start>=end)throw new IOException("Invalid event dates");
                text.append("  ").append(date.format(new java.util.Date(start))).append(" – ").append(date.format(new java.util.Date(end))).append(" · ").append(campusString(row,"venue",120)).append('\n');
            }
            count++;deadline=Math.min(deadline,end);
        }
        if(count==0)text.append("No matching approved entries.\n");
        text.append("listing".equals(kind)?"No checkout, escrow or buyer protection. Use the web account for private seller contact and reporting.":"Event announcements only. No ticket sales.");
        campusText.setText(text.toString());campusText.removeCallbacks(expireCampus);campusText.postDelayed(expireCampus,Math.max(1,deadline-now));status.setText("Campus board checked.");
    }
    private void renderLiveBroadcasts(String json)throws Exception{
        JSONArray rows=new JSONArray(json);if(rows.length()>12)throw new IOException("Invalid broadcast list");
        StringBuilder text=new StringBuilder("Provider-confirmed broadcasts at last check\n");java.util.HashSet<String> ids=new java.util.HashSet<>();int count=0;long now=System.currentTimeMillis(),deadline=now+30000;
        for(int i=0;i<rows.length();i++){
            JSONObject item=rows.getJSONObject(i);Object rawId=item.get("id"),rawCreator=item.get("creatorId"),rawTitle=item.get("title"),rawName=item.get("displayName"),rawHandle=item.get("handle"),rawExpiry=item.get("expiresAt");
            if(!(rawId instanceof String)||!(rawCreator instanceof String)||!(rawTitle instanceof String)||!(rawName instanceof String)||!(rawHandle instanceof String)||!(rawExpiry instanceof String))throw new IOException("Invalid broadcast list");
            String id=(String)rawId,title=(String)rawTitle,name=(String)rawName,handle=(String)rawHandle;
            if(!NativeAccountTransport.ID.matcher(id).matches()||!NativeAccountTransport.ID.matcher((String)rawCreator).matches()||!ids.add(id)||title.length()>120||name.length()>60||handle.length()>24)throw new IOException("Invalid broadcast list");
            long expires=Instant.parse((String)rawExpiry).toEpochMilli();if(expires<=now)continue;deadline=Math.min(deadline,expires);count++;text.append("• ").append(title).append("\n  ").append(name).append(" · @").append(handle).append('\n');
        }
        if(count==0)text.append("No live broadcasts confirmed.\n");
        text.append("Native playback is not available in this build.");liveText.setText(text.toString());liveText.removeCallbacks(expireLive);liveText.postDelayed(expireLive,Math.max(1,deadline-now));status.setText("Broadcast list checked.");
    }
    private void confirmReplacement(String request){
        if(busy||!NativeAccountTransport.ID.matcher(request).matches())return;
        new android.app.AlertDialog.Builder(this).setTitle("Replace private evidence?")
            .setMessage("A new verification request may be created. Previous evidence and decisions remain in the audit history. This does not verify your account.")
            .setNegativeButton("Cancel",null).setPositiveButton("Request replacement",(dialog,which)->{
                clearFile();run(()->{
                    JSONObject result=new JSONObject(client.replaceIdentity(request));
                    String successor=result.getString("requestId"),state=result.getString("status");
                    if(!NativeAccountTransport.ID.matcher(successor).matches()||successor.equals(request)||!Arrays.asList("pending","approved","rejected","revoked").contains(state)||!(result.get("replayed") instanceof Boolean))throw new IOException("Unconfirmed replacement");
                    Instant.parse(result.getString("expiresAt"));
                    String account=client.account();JSONArray records=new JSONObject(account).getJSONArray("requests");boolean found=false;
                    for(int i=0;i<records.length();i++)if(successor.equals(records.getJSONObject(i).getString("id")))found=true;
                    if(!found)throw new IOException("Replacement unavailable in current account");return account;
                },value->{render(value);status.setText("Replacement request recorded. Check the latest request before selecting evidence.");},"Requesting replacement…");
            }).show();
    }
    private void pick(String request){if(busy||!eligibleRequests.contains(request))return;clearFile();selectedRequest=request;Intent intent=new Intent(Intent.ACTION_OPEN_DOCUMENT);intent.addCategory(Intent.CATEGORY_OPENABLE);intent.setType("*/*");intent.putExtra(Intent.EXTRA_MIME_TYPES,new String[]{"image/jpeg","image/png","application/pdf"});intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);try{startActivityForResult(intent,PICK_EVIDENCE);}catch(RuntimeException e){clearFile();status.setText("Document picker is unavailable.");}}
    @Override protected void onActivityResult(int request,int result,Intent data){super.onActivityResult(request,result,data);if(request!=PICK_EVIDENCE)return;if(result==RESULT_OK&&data!=null&&data.getData()!=null&&"content".equals(data.getData().getScheme())&&selectedRequest!=null){selectedFile=data.getData();}else clearFile();if(visible&&selectedFile!=null){fileText.setText("Document selected. Refresh account before submitting.");if(!busy)load();}update();}
    private void submitEvidence(){if(selectedFile==null||!eligibleRequests.contains(selectedRequest))return;final Uri uri=selectedFile;final String request=selectedRequest;
        run(()->{String mime=getContentResolver().getType(uri);if(!Arrays.asList("image/jpeg","image/png","application/pdf").contains(mime))throw new IOException("Invalid evidence type");byte[] bytes;
            try(InputStream in=getContentResolver().openInputStream(uri)){if(in==null)throw new IOException("File unavailable");ByteArrayOutputStream out=new ByteArrayOutputStream();byte[] buffer=new byte[8192];for(int n;(n=in.read(buffer))!=-1;){if(Thread.currentThread().isInterrupted()||n>NativeAccountTransport.MAX_EVIDENCE-out.size())throw new IOException("Evidence too large");out.write(buffer,0,n);}bytes=out.toByteArray();}
            try{client.uploadIdentity(request,mime,bytes);}finally{Arrays.fill(bytes,(byte)0);}return client.account();},v->{clearFile();render(v);status.setText("Evidence receipt recorded. Independent review is still required.");},"Submitting private evidence…");
    }
}
