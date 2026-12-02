import './globals.css';
import './frontend-revamp.css';
import AppearanceProvider from './AppearanceProvider.jsx';
import AppShell from './AppShell.jsx';
import {broadcastUiEnabled} from '../../../packages/hosted-core/src/creator-broadcast-runtime.mjs';
import HostedAccountProvider from './HostedAccountProvider.jsx';
import {generalMediaEnabled} from '../../../packages/content-core/src/general-media-runtime.mjs';
import {readMediaMode} from '../../../packages/platform-core/src/media-mode.mjs';
export const metadata={referrer:'no-referrer',title:'Student Creators | Worthkind',description:'Discover original student-created videos, notes, projects and campus communities.'};
export default function RootLayout({children}){
 return <html lang="en" data-appearance="dark" suppressHydrationWarning><body className="creator-body"><a className="skip" href="#main">Skip to content</a><HostedAccountProvider hosted={process.env.APP_DATA_MODE==='hosted'} generalMediaEnabled={generalMediaEnabled(process.env)} textPostsEnabled={process.env.STUDENT_CREATORS_TEXT_POSTS_ENABLED==='true'&&process.env.STUDENT_CREATORS_TEXT_POSTS_SCHEMA_READY==='true'} identityResubmissionEnabled={process.env.STUDENT_CREATORS_IDENTITY_RESUBMISSION_ENABLED==='true'&&process.env.STUDENT_CREATORS_IDENTITY_STATUS_ENABLED==='true'&&process.env.STUDENT_CREATORS_IDENTITY_DATA_POLICY_APPROVED==='true'} messageIdempotencyEnabled={process.env.STUDENT_CREATORS_MESSAGE_IDEMPOTENCY_ENABLED==='true'} broadcastsEnabled={broadcastUiEnabled(process.env)} mediaMode={readMediaMode(process.env)}><AppearanceProvider><AppShell>{children}</AppShell></AppearanceProvider></HostedAccountProvider></body></html>;
}
