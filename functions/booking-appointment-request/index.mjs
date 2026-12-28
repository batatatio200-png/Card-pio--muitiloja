import { makeBookingHandler } from '../_booking-gateway.mjs';
const handler = makeBookingHandler('booking_public_request_appointment');
export const onRequest = (context) => handler(context.request, context);
