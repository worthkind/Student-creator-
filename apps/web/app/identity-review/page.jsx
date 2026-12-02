'use client';
import {useHostedAccount} from '../HostedAccountProvider.jsx';
import {ReviewerIdentityWorkspace} from '../IdentityVersionWorkflow.jsx';
export default function IdentityReviewPage(){const account=useHostedAccount();return <main id="main" className="main hosted-workspace"><h1>Private identity review</h1><ReviewerIdentityWorkspace key={account?.session.userId||account?.session.state||'guest'}/></main>;}
