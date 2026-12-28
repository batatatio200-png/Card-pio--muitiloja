import { makeBookingHandler } from './_booking-gateway.mjs';
const handler = makeBookingHandler('booking_public_request_appointment');
export const onRequestPost = (context) => handler(context.request, context);
