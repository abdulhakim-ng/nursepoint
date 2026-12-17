# Paystack Test Mode checklist (owner-run, test keys only)
Use Paystack test cards from https://paystack.com/docs/payments/test-payments . Mark each line Pass/Fail.
1. Payments disabled: checkout shows "not open", Pay button disabled.
2. Enable payments. Open a paid book as a student: price, fee, total shown before paying.
3. Pay Read Online with a successful test card: redirected back, "Payment successful", Read button works, Download NOT available.
4. Pay Download for the same book: download works; PDF link is temporary.
5. Cancel/close on the Paystack page: "Payment not completed", no access.
6. Declined test card: "Payment failed", no access.
7. Open payment-result URL of an unpaid reference by hand: no access.
8. My Payments lists all attempts with correct statuses; another student cannot see them.
9. Admin > Payments: payment appears, amounts match, Paystack fee reported.
10. Paystack Dashboard > Webhooks > Logs: charge.success delivered with HTTP 200; resend it: no duplicate access.
11. Manual refund: refund in the Paystack test dashboard, record it in Admin, mark completed with the refund reference: purchase "refunded", that access removed.
12. Switch fee policy to Owner pays: checkout shows no fee; switch back to Customer pays.
13. Check the phone layout of checkout, result, My Payments.
