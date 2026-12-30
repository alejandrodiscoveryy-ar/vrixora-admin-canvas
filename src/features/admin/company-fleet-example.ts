// Fictional deliveries to public road blocks from the bundled OSM snapshot.
// No customer names, house numbers, phone numbers or production records.
export const fleetPickup="Calle I e/ 15 y 17, Vedado";
export const fleetAddresses=[
 "11 entre avenida de los presidentes y calle f, vedado",
 "animas entre aramburu y oquendo, centro habana",
 "albear entre a y san quintin, cerro",
 "11 entre 42 y 44, miramar",
 "47 entre 108 y 110, marianao",
 "10 entre a y b, lawton",
 "2 entre avenida quinta y avenida tercera, guanabacoa",
 "calle h entre 11 y 13, vedado",
 "animas entre campanario y escobar, centro habana",
 "buenos aires entre angel y paz, cerro",
 "42 entre 1ra a y 1ra avenida, miramar",
 "110 entre 51 y 59, marianao",
 "10 entre c y d, lawton",
 "avenida quinta entre 3 y 5, guanabacoa",
 "avenida de los presidentes calle g entre 13 y 15, vedado",
];
export const fleetParcels=fleetAddresses.map((address,i)=>({parcel_key:"F"+(i+1),recipient_name:"Entrega ficticia "+(i+1),address}));
