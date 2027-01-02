# Transaction attachments

A file added to a transaction is a row of its own in `Attachments`: the transaction and the name of the
file on the server. The bytes live on the server, in the folder of the household.

Code: `ui/record/files.dart` (adding, removing, opening), `struct/uploadAttachment.dart` (the name and
the upload), `setAttachments` and `deleteUnusedFiles` in `struct/ledgerActions.dart`, and
`server/lib/src/attachments/attachment_routes.dart`.

## Adding

A camera photo, a picture from the gallery or any file. The app puts the time before the name, leaves
only characters that are safe in an address, and uploads the file at once. The row is written together
with the transaction. There is no queue for a time without a connection: a failed upload adds nothing.

## Opening

A picture opens in a sheet. Anything else is saved to the device's downloads, because the address of a
file works only with the session of the app.

## Removing

A file is deleted from the server when no transaction names it any more:

- a file added in the form and removed again, or left in a form that was not saved, goes at once;
- a file taken off a saved transaction goes when the form is saved;
- the files of a deleted transaction stay while the transaction can still be returned from the
  history.

`DELETE /attachments/<name>` refuses a name that a transaction still has.

## Older data

Before v49 the address of a file was written into the note of the transaction. Conversion moves such
addresses into rows ([database.md](database.md#titles-and-notes)). Addresses of other sites stay in the
title as text.

Files are not part of a household's portable copy. Only an archive of the whole server has them.

---

Storage and access: [../server/storage.md](../server/storage.md). Why not a cloud drive:
[self-hosted services](../../specs/03-stage-1-kill-google.md).
