const labels={reserved:'Upload reserved — retry the same file',quarantined:'Scanning evidence',clean:'Awaiting authorized review',malicious:'Evidence blocked — contact support',inconclusive:'Scan could not be confirmed — contact support'};
export function identityReviewState(request,now=Date.now()){
 const state=request.evidenceState;
 const received=['quarantined','clean','malicious','inconclusive'].includes(state);
 const canUpload=request.method==='manual_id'&&request.status==='pending'&&Date.parse(request.expiresAt)>now&&(state===undefined||state===null||state==='reserved');
 const decision={approved:'Review approved — eligibility is checked separately',rejected:'Review rejected',revoked:'Verification revoked'}[request.status];
 const expired=Date.parse(request.expiresAt)<=now;
 return {received,canUpload,label:decision??(expired?'Request expired — contact support':state===undefined?'Scan status unavailable':state===null?'No evidence received':labels[state]??'Scan status unavailable')};
}
