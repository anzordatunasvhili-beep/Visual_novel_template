Layered dialogue portraits - one folder per character id (player, lirael, sera, morwen ...).
EVERY file of a character has the SAME canvas size and the figure in the same place,
so switching expression or clothes never makes the portrait jump.

  <char>/body.png            the neutral base (code "neutral"); without it the blank image is shown
  <char>/face_<code>.png     an expression, using the standard codes below
  <char>/<item_id>.png       one layer per clothing item from data/items.json (silk_vest.png ...)

Standard expression codes (data/expressions.json - add new ones there):
  neutral  smile  excited  teary_joy  sad  surprised  annoyed  angry  disgust  shocked  embarrassed  flustered
Each code has a fallback (teary_joy -> excited -> smile -> neutral), so a character may have only some of them.
Scenes may also use aliases: default=neutral, pensive=sad, shout=angry, stern=annoyed, happy=smile ...

Two kinds of art:
  * face layers on top of the body (small face/eyes/mouth images) - the default;
  * full-bust images per expression (like morwen/): set "faces_replace_body": true on the character.
"portrait_bust": true makes the image end at the dialogue box top.

From painted busts on a plain backdrop, make a clean, aligned set with:
  python -I tools/portraits/cut_portraits.py "<folder>" <char_id> --ref smile.png --body Base.jpg
(removes the backdrop, aligns all images to the reference, crops them to one shared canvas, names them by code)
