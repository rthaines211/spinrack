# Found a security hole?

Tell it privately first, so that nobody can use it before there is a fix.

1. Open [**Report a vulnerability**](https://github.com/rthaines211/spinrack/security/advisories/new).
   You need a free GitHub account.
2. Say what someone could do with it, how you did it, and which version you have: in LCS
   it is under **LCS → About LCS**, in SpinRack under **Settings**.
3. Send it. Only you and the maintainer can read it.

**Please don't** put it in an issue, a pull request or a post before it is fixed. If that
page doesn't open, make an [issue](https://github.com/rthaines211/spinrack/issues/new)
that says only "I found a security hole", without what it is, and you get a private place
for the rest.

LCS and SpinRack are made by one person, so an answer can take some days. Fixes go in the
newest version only. When it is out, the hole is described in its release notes, with your
name if you like.

**What counts:** reading someone's library, password or sign-in from another device or app,
an LCS update that isn't ours, or a comic that takes over or crashes the app.

**Known, and not a hole:** at home LCS talks plain `http`, so someone on your network can
read along. For holes in the server alone (also in Docker), use
[its page](https://github.com/rthaines211/local-comic-server/security/advisories/new).
