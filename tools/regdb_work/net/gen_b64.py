import base64
d = open('hash_run.sh','rb').read().replace(b'\r', b'')
open('hash_run.b64','w').write(base64.b64encode(d).decode())
