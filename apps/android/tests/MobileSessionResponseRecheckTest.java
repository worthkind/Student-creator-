package org.worthkind.studentcreators;

import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;

public final class MobileSessionResponseRecheckTest {
    private static final String TOKEN = "eyJtest.synthetic.signature";
    private static final String ID = "12345678-1234-4234-8234-123456789abc";
    private static final String OTHER = "22345678-1234-4234-8234-123456789abc";
    private static int passed, failed;
    private static void require(boolean value) { if (!value) throw new AssertionError(); }
    private interface Case { void run() throws Exception; }
    private static void test(String name, Case c) {
        try { c.run(); passed++; System.out.println("PASS " + name); }
        catch (Throwable e) { failed++; System.out.println("FAIL " + name + ": " + e); }
    }
    private static void checkDenial(int status, Case c) throws Exception {
        try { c.run(); } catch (MobileSessionBoundary.Denied e) { require(e.status() == status); return; }
        throw new AssertionError("Released private response");
    }
    public static void main(String[] args) {
        for (int status : new int[]{401,403,503}) test("revocation or unavailable verification during read " + status, () -> {
            AtomicInteger state = new AtomicInteger(200);
            MobileSessionBoundary s = new MobileSessionBoundary(() -> 1000, b -> {
                if (state.get() != 200) throw new MobileSessionBoundary.Denied(state.get()); return ID;
            });
            s.accept(TOKEN, 2000);
            checkDenial(status, () -> s.read(b -> { state.set(status); return "private"; }));
            require(s.hasSession() == (status == 503));
        });
        test("changed owner after request", () -> {
            String[] actor = {ID};
            MobileSessionBoundary s = new MobileSessionBoundary(() -> 1000, b -> actor[0]);
            s.accept(TOKEN, 2000);
            checkDenial(403, () -> s.read(b -> { actor[0] = OTHER; return "private"; }));
            require(!s.hasSession());
        });
        test("expired response rejected", () -> {
            AtomicLong now = new AtomicLong(1000);
            MobileSessionBoundary s = new MobileSessionBoundary(now::get, b -> ID);
            s.accept(TOKEN, 2000);
            checkDenial(401, () -> s.read(b -> { now.set(2000); return "private"; }));
        });
        test("successful read verifies twice", () -> {
            AtomicInteger checks = new AtomicInteger();
            MobileSessionBoundary s = new MobileSessionBoundary(() -> 1000, b -> { checks.incrementAndGet(); return ID; });
            s.accept(TOKEN, 2000); require("ok".equals(s.read(b -> "ok"))); require(checks.get() == 3);
        });
        System.out.printf("Android response cases: %d passed, %d failed%n", passed, failed);
        if (failed != 0) System.exit(1);
    }
}
