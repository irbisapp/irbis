"""One SSH login over standard input and output, for testSSH. Opens no port. Accepts only the key made for that test."""
import fcntl, os, pty, signal, struct, sys, termios
from twisted.conch import avatar, checkers
from twisted.conch.ssh import connection, factory, keys, session, transport, userauth
from twisted.cred import checkers as cc, credentials, error, portal
from twisted.python import failure
from twisted.internet import error as ierror, defer, fdesc, process, protocol, reactor, stdio
from zope.interface import implementer
HOME = sys.argv[1]; key = lambda n: keys.Key.fromFile(HOME + '/' + n)

@implementer(session.ISession)
class User(avatar.ConchUser):
    def __init__(self): super().__init__(); self.channelLookup[b'session'] = session.SSHSession; self.fd = None
    def getPty(self, term, size, modes): self.term, self.size = term, size
    def windowChanged(self, size): self.size = size; self.fit()
    def fit(self): self.fd is not None and fcntl.ioctl(self.fd, termios.TIOCSWINSZ, struct.pack('4H', *self.size))
    def openShell(self, proto):
        pid, fd = pty.fork()
        if not pid:
            for s in (signal.SIGINT, signal.SIGPIPE, signal.SIGCHLD): signal.signal(s, signal.SIG_DFL)
            os.chdir(HOME); os.execve('/bin/sh', ['sh', '-i'], {'HOME': HOME, 'PATH': '/usr/bin:/bin', 'TERM': self.term.decode(), 'PS1': 'remote% '})
        self.fd, self.pid = fd, pid; self.fit(); fdesc.setNonBlocking(fd); user = self
        class Reader(protocol.Protocol): pass
        from twisted.internet import abstract
        class End(abstract.FileDescriptor):
            def fileno(self): return fd
            def doRead(self): return fdesc.readFromFD(fd, proto.outReceived)
            def writeSomeData(self, d): return fdesc.writeToFD(fd, d)
            def connectionLost(self, why): super().connectionLost(why); os.close(fd); user.fd = None; proto.processEnded(failure.Failure(ierror.ProcessDone(0))); reactor.callLater(.2, lambda: reactor.running and reactor.stop())
        end = End(reactor); end.connected = 1; end.startReading(); proto.makeConnection(end)
    def execCommand(self, proto, cmd): raise Exception('no')
    def eofReceived(self): pass
    def closed(self): pass

@implementer(cc.ICredentialsChecker)
class OnlyMe:
    credentialInterfaces = (credentials.ISSHPrivateKey,)
    def requestAvatarId(self, c):
        k = key('me.pub')
        if c.blob != k.blob(): return defer.fail(error.UnauthorizedLogin())
        if not c.signature: from twisted.conch.error import ValidPublicKey; return defer.fail(ValidPublicKey())
        return defer.succeed(c.username) if k.verify(c.signature, c.sigData) else defer.fail(error.UnauthorizedLogin())
class Realm:
    def requestAvatar(self, name, mind, *i): return i[0], User(), lambda: None
class F(factory.SSHFactory):
    services = {b'ssh-userauth': userauth.SSHUserAuthServer, b'ssh-connection': connection.SSHConnection}
    publicKeys = {b'ssh-ed25519': key('host.pub')}; privateKeys = {b'ssh-ed25519': key('host')}
    def getPrimes(self): return None
f = F(); f.portal = portal.Portal(Realm(), [OnlyMe()]); f.startFactory(); p = f.buildProtocol(None)
real = p.connectionMade
def made(): p.transport.setTcpNoDelay = lambda *_: None; p.transport.setTcpKeepAlive = lambda *_: None; real()
p.connectionMade = made; lost = p.connectionLost
def gone(why): lost(why); reactor.callLater(0, lambda: reactor.running and reactor.stop())
p.connectionLost = gone; stdio.StandardIO(p); reactor.run()
