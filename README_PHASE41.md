# SmartTrade Phase 41 — Two-Way Support Chat File Attachments

Phase 41 extends the existing private Support Center so both registered clients and authorized support administrators can send images and documents in the live chat.

## What changed
- Client Support Center (`support.html`) now supports image/document attachments.
- Admin Support Console (`admin-support.html`) now supports image/document attachments.
- Images render as previews inside the conversation.
- Documents render as secure file cards with an Open button.
- Attachments use a **private** Supabase Storage bucket named `support-attachments`.
- Attachment metadata is stored in `public.support_attachments` with RLS.
- Storage object paths are scoped to conversation and uploader IDs.
- Signed URLs are generated only for authenticated users who can access the conversation.
- Realtime support messaging remains enabled.
- Existing text chat, typing indicators, conversation status, and admin authorization are preserved.
- No Supabase service-role key is added to browser code.

## Allowed attachments
- JPEG, PNG, GIF, WebP
- PDF
- DOC, DOCX
- XLS, XLSX
- PPT, PPTX
- TXT, CSV

Maximum size: **10 MB per file**.

## Supabase SQL
Run `support-chat-attachments.sql` in the Supabase SQL Editor before deploying the Phase 41 ZIP.

The SQL creates/configures the private Storage bucket, attachment metadata table, RLS policies, and Realtime publication entry.

The final two SELECT statements are verification queries; they are expected to return the bucket row and attachment table columns.

## Deployment
1. Run `support-chat-attachments.sql` in Supabase.
2. Confirm the SQL completes without errors.
3. Deploy the full Phase 41 ZIP to Vercel.
4. Sign in as a client and open Support Center.
5. Send an image to the admin.
6. Confirm the admin sees the image preview.
7. Send a document from the admin console.
8. Confirm the client sees the document card and can open it.
9. Confirm normal text chat and typing indicators still work.
10. Confirm a normal client cannot access `admin-support.html` as an administrator.

## Security notes
- The Storage bucket is private.
- Browser code uses only the existing publishable/anon Supabase client configuration.
- Attachment access is controlled by Supabase Storage policies and `support_is_admin()` / conversation ownership checks.
- Do not add a service-role key to any HTML, JavaScript, or Vercel static environment exposed to the browser.

## Demo disclaimer
SmartTrade remains a development/demo paper-trading platform. It is not a real-money brokerage and does not provide custody or claim live execution or regulated brokerage services.