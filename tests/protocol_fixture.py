"""Local synthetic server for the Swift client's interoperable wire format.

No official binaries, user PINs, desktop identities, or Workshop assets.
"""
import json
import socket
import struct
import subprocess
import sys
import threading
from cryptography.hazmat.primitives import hashes, padding
from cryptography.hazmat.primitives.asymmetric import rsa, padding as asymmetric_padding
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

def package():
    project = json.dumps({'title': 'Synthetic fixture', 'file': 'wallpaper.mp4'}).encode()
    files = [('project.json', project), ('wallpaper.mp4', b'test-video-payload')]
    table = struct.pack('<I', 8) + b'PKGM0014' + struct.pack('<I', len(files))
    data = b''
    for name, payload in files:
        table += struct.pack('<I', len(name)) + name.encode() + struct.pack('<II', len(data), len(payload))
        data += payload
    return table + data

def serve_connection(listener, errors, previous):
    try:
        conn, _ = listener.accept()
        with conn:
            conn.settimeout(20)
            def exact(n):
                data = b''
                while len(data) < n:
                    chunk = conn.recv(n-len(data))
                    if not chunk: raise EOFError('client disconnected')
                    data += chunk
                return data
            def frame():
                n, = struct.unpack('<I', exact(4))
                assert 0 < n <= 4096
                return exact(n)
            def send(data):
                encoded = struct.pack('<I', len(data)) + data
                # Deliberately split header and payload at arbitrary boundaries.
                for i in range(0, len(encoded), 7): conn.sendall(encoded[i:i+7])
            private = rsa.generate_private_key(public_exponent=65537, key_size=2048)
            public = private.public_key().public_numbers()
            for value in [public.e, public.n]: send(value.to_bytes((value.bit_length()+7)//8, 'big'))
            oaep = asymmetric_padding.OAEP(mgf=asymmetric_padding.MGF1(hashes.SHA1()), algorithm=hashes.SHA1(), label=None)
            identity = private.decrypt(frame(), oaep)
            trusted = previous.get('key', private)
            iv, key = [trusted.decrypt(frame(), oaep) for _ in range(2)]
            if previous: assert identity == previous['identity']
            assert len(identity) == 36 and len(iv) == 16 and len(key) == 32
            def crypt(data, encrypt):
                cipher = Cipher(algorithms.AES(key), modes.CBC(iv))
                if encrypt:
                    p = padding.PKCS7(128).padder(); data = p.update(data) + p.finalize()
                    c = cipher.encryptor(); return c.update(data) + c.finalize()
                c = cipher.decryptor(); data = c.update(data) + c.finalize()
                p = padding.PKCS7(128).unpadder(); return p.update(data) + p.finalize()
            def message(obj): send(crypt(json.dumps(obj).encode(), True))
            auth = json.loads(crypt(frame(), False))
            assert auth['pin'] == ('' if previous else '5678') and auth['version'] == 4 and auth['mpkgVersion'] == 'PKGM0020'
            previous.update(key=trusted, identity=identity)
            message({'status': 'AuthOK'})
            message({'command': 'heartbeat'})
            body = package()
            for index in range(2):
                message({'command': 'beginUpload', 'count': 1, 'file': f'{index}.mpkg', 'title': 'Fixture'})
                message({'command': 'transmissionStart', 'size': len(body), 'file': f'{index}.mpkg'})
                for offset in range(0, len(body), 31):
                    block = body[offset:offset+31]
                    message({'command': 'transmissionContinue', 'size': len(block)})
                    send(crypt(block, True))
            while conn.recv(1024): pass
    except Exception as error: errors.append(error)

def serve(listener, errors):
    previous = {}
    for _ in range(2):
        serve_connection(listener, errors, previous)
        if errors: return

if __name__ == '__main__':
    with socket.socket() as listener:
        listener.bind(('127.0.0.1', 0)); listener.listen(1); listener.settimeout(30)
        errors = []
        thread = threading.Thread(target=serve, args=(listener, errors), daemon=True); thread.start()
        result = subprocess.run([sys.argv[1], str(listener.getsockname()[1])], timeout=40)
        thread.join(timeout=5)
        if errors: raise errors[0]
        if thread.is_alive(): raise RuntimeError('Fixture did not finish')
        sys.exit(result.returncode)
